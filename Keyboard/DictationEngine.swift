// Runs one dictation from tap to text: open the mic, collect audio, transcribe.

import UIKit

@MainActor
final class DictationEngine {
    /// Shared, because iOS can rebuild the keyboard's view while its process
    /// (and the loaded speech model) lives on.
    static let shared = DictationEngine()

    enum Phase { case idle, starting, listening, transcribing }

    private(set) var phase: Phase = .idle { didSet { if phase != oldValue { onPhase?(phase) } } }
    /// False until the speech model is in memory.
    private(set) var isModelReady = false
    private(set) var listeningSince: Date?

    var onPhase: ((Phase) -> Void)?
    var onLevel: ((Float) -> Void)?
    var onText: ((String) -> Void)?
    var onProblem: ((String) -> Void)?

    /// Limits memory, and how long a forgotten recording can run.
    private static let maxSeconds = 300.0

    private var transcriber: Transcriber?
    private var capture: WebMicCapture?
    private weak var host: UIView?
    private var resampler: Resampler?
    private var samples: [Float] = []
    private var stopping = false
    private var attempt = 1
    private var rebuilds = 0
    private var watchdog: Task<Void, Never>?

    /// Call when the keyboard appears, so nothing has to wait for the first tap.
    func prepare(host: UIView) {
        self.host = host
        if phase == .idle, capture?.isHosted(in: host) != true { rebuildCapture() }
        loadModel()
    }

    func start(host: UIView) {
        guard phase == .idle else { return }
        guard SpeechModel.isDownloaded else {
            onProblem?("Open the FreePhoneWisprFlow app to download the speech model")
            return
        }
        self.host = host
        loadModel()  // recording doesn't wait for this; transcribing does
        if capture?.isHosted(in: host) != true { rebuildCapture() }
        stopping = false
        rebuilds = 0
        phase = .starting
        openMic(attempt: 1)
    }

    /// Stops listening. The text arrives through onText.
    func finish() {
        switch phase {
        case .starting:
            cancel()
        case .listening where !stopping:
            stopping = true
            capture?.stop()
            // The page confirms with "stopped". If it doesn't, carry on with
            // the audio that already arrived.
            watch(for: 1) { $0.transcribe() }
        default:
            break
        }
    }

    func cancel() {
        guard phase == .starting || phase == .listening else { return }
        capture?.stop()
        reset()
    }

    // MARK: - Setup

    private func loadModel() {
        guard transcriber == nil, SpeechModel.isDownloaded, let folder = SpeechModel.folder else { return }
        let transcriber = Transcriber(folder: folder)
        self.transcriber = transcriber
        Task {
            do {
                let began = Date()
                try await transcriber.load()
                isModelReady = true
                log.info("Model loaded in \(Date().timeIntervalSince(began), format: .fixed(precision: 1)) s")
                onPhase?(phase)
            } catch {
                log.error("Model load failed: \(error, privacy: .public)")
                self.transcriber = nil  // try again next time
            }
        }
    }

    private func rebuildCapture() {
        capture?.tearDown()
        capture = nil
        guard let host else { return }
        let capture = WebMicCapture(host: host)
        capture.onEvent = { [weak self] in self?.handle($0) }
        self.capture = capture
    }

    private func openMic(attempt: Int) {
        self.attempt = attempt
        samples.removeAll()
        resampler = nil
        capture?.start()
        watch(for: 2.5) { $0.micDidNotOpen() }
    }

    /// The mic can hang without an error, for example while the app you're
    /// typing in plays a video. A fresh page usually fixes it.
    private func micDidNotOpen() {
        guard phase == .starting else { return }
        guard attempt == 1 else {
            capture?.stop()
            reset()
            onProblem?("The mic didn't start. Pause any audio and try again")
            return
        }
        rebuildCapture()
        openMic(attempt: 2)
    }

    private func watch(for seconds: Double, then action: @escaping @MainActor (DictationEngine) -> Void) {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled else { return }
            action(self)
        }
    }

    private func reset() {
        watchdog?.cancel()
        samples.removeAll()
        resampler = nil
        listeningSince = nil
        stopping = false
        phase = .idle
    }

    // MARK: - Audio

    private func handle(_ event: WebMicCapture.Event) {
        switch event {
        case .started(let rate):
            guard phase == .starting else { return }
            resampler = Resampler(inputRate: rate)
            if resampler == nil { micDidNotOpen() }
        case .samples(let chunk):
            receive(chunk)
        case .stopped:
            if phase == .listening { transcribe() } else if phase == .starting { micDidNotOpen() }
        case .failed(let message):
            log.error("Mic error: \(message, privacy: .public)")
            guard phase == .starting else { return }
            reset()
            onProblem?("Can't use the mic. Allow it in the FreePhoneWisprFlow app")
        case .broken:
            switch phase {
            case .listening: capture = nil; transcribe()
            case .starting: micDidNotOpen()
            case .idle where rebuilds < 3: rebuilds += 1; rebuildCapture()
            default: capture = nil
            }
        }
    }

    private func receive(_ chunk: [Float]) {
        guard phase == .starting || phase == .listening, let resampler else { return }
        if phase == .starting {
            // All zeros means a dead mic, not a quiet room. Keep waiting.
            guard chunk.contains(where: { $0 != 0 }) else { return }
            watchdog?.cancel()
            listeningSince = Date()
            phase = .listening
        }
        samples += resampler.process(chunk)
        onLevel?(Loudness.rms(chunk))
        if Double(samples.count) > Self.maxSeconds * Resampler.outputRate { finish() }
    }

    private func transcribe() {
        guard phase == .listening else { return }
        let audio = samples + (resampler?.finish() ?? [])
        guard Double(audio.count) > 0.3 * Resampler.outputRate, Loudness.peak(audio) > Loudness.silence else {
            reset()
            onProblem?("Didn't hear anything")
            return
        }
        watchdog?.cancel()
        samples.removeAll()
        resampler = nil
        listeningSince = nil
        stopping = false
        phase = .transcribing
        loadModel()
        let transcriber = transcriber
        Task {
            do {
                let began = Date()
                let raw = try await transcriber?.transcribe(audio) ?? ""
                log.info("Transcribed \(Double(audio.count) / 16_000, format: .fixed(precision: 1)) s in \(Date().timeIntervalSince(began) * 1000, format: .fixed(precision: 0)) ms")
                let text = TextCleanup.clean(raw, replacements: TextCleanup.parseReplacements(Settings.replacements))
                phase = .idle
                if text.isEmpty { onProblem?("Didn't catch that") } else { onText?(text) }
            } catch {
                log.error("Transcription failed: \(error, privacy: .public)")
                phase = .idle
                onProblem?("Couldn't turn that into text. Try again")
            }
        }
    }
}
