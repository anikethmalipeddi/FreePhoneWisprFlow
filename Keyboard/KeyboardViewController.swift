// The keyboard: a top bar with the mic button, and the keys below it.

import UIKit

final class KeyboardViewController: UIInputViewController, KeysViewDelegate {
    private let engine = DictationEngine.shared
    private let keys = KeysView()
    private let listening = ListeningView()
    private let status = UILabel()
    private let sideButton = UIButton(configuration: .plain())
    private let micButton = UIButton(configuration: .filled())
    private let haptic = UIImpactFeedbackGenerator(style: .medium)

    private var clock: Timer?
    private var message: String?
    private var messageTask: Task<Void, Never>?
    /// The last dictated text, while Undo can still remove it.
    private var undoable: String?
    private var lastSpaceTap = Date.distantPast
    private var startedThisPress = false

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        buildLayout()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        connectEngine()
        if hasFullAccess {
            Settings.keyboardSeen = true
            engine.prepare(host: view)
        }
        refreshKeys()
        render()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // Never leave the mic on behind a closed keyboard.
        engine.cancel()
        keys.releaseAll()
        clock?.invalidate()
        clock = nil
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        keys.showsGlobe = needsInputModeSwitchKey
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        refreshKeys()
    }

    private func connectEngine() {
        engine.onPhase = { [weak self] phase in
            guard let self else { return }
            if phase == .starting { self.listening.begin() }
            if phase == .listening { self.haptic.impactOccurred() }  // "go ahead, talk"
            self.render()
        }
        engine.onLevel = { [weak self] in self?.listening.push(level: $0) }
        engine.onText = { [weak self] in self?.insertDictation($0) }
        engine.onProblem = { [weak self] in self?.show($0) }
    }

    // MARK: - Dictation

    // Listening starts as the finger lands, so the first word isn't lost. The
    // rest of that same press is ignored, and the next tap finishes.
    private func micDown() {
        guard engine.phase == .idle else { return }
        startedThisPress = true
        guard hasFullAccess else {
            show("Turn on Allow Full Access for FreePhoneWisprFlow in Settings")
            return
        }
        forgetUndo()
        message = nil
        haptic.prepare()
        engine.start(host: view)
    }

    private func micUp() {
        if startedThisPress { startedThisPress = false } else { finish() }
    }

    private func finish() {
        guard engine.phase == .listening else { return }
        haptic.impactOccurred(intensity: 0.6)
        engine.finish()
    }

    private func insertDictation(_ text: String) {
        let fitted = TextCleanup.fit(text, before: textDocumentProxy.documentContextBeforeInput,
                                     after: textDocumentProxy.documentContextAfterInput)
        textDocumentProxy.insertText(fitted)
        undoable = fitted
        message = nil
        refreshKeys()
        render()
    }

    private func undoDictation() {
        guard let text = undoable else { return }
        forgetUndo()
        for _ in text { textDocumentProxy.deleteBackward() }
        refreshKeys()
        render()
    }

    /// Undo deletes backwards from the cursor, so it's only safe until
    /// something else is typed or the cursor moves.
    private func forgetUndo() {
        guard undoable != nil else { return }
        undoable = nil
        render()
    }

    // MARK: - Typing

    func keysView(_ view: KeysView, type text: String) {
        forgetUndo()
        if text == " ", Date().timeIntervalSince(lastSpaceTap) < 0.5, endsWithWordAndSpace {
            textDocumentProxy.deleteBackward()
            textDocumentProxy.insertText(". ")
            lastSpaceTap = .distantPast
        } else {
            textDocumentProxy.insertText(text)
            lastSpaceTap = text == " " ? Date() : .distantPast
        }
        if view.shift == .once { view.shift = .off }
        refreshKeys()
    }

    func keysViewDelete(_ view: KeysView) {
        forgetUndo()
        textDocumentProxy.deleteBackward()
        refreshKeys()
    }

    func keysViewReturn(_ view: KeysView) {
        forgetUndo()
        textDocumentProxy.insertText("\n")
        refreshKeys()
    }

    func keysView(_ view: KeysView, moveCursorBy offset: Int) {
        forgetUndo()
        textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
    }

    private var endsWithWordAndSpace: Bool {
        guard let before = textDocumentProxy.documentContextBeforeInput, before.hasSuffix(" ") else { return false }
        return before.dropLast().last.map { $0.isLetter || $0.isNumber } ?? false
    }

    /// Capitalizes the start of a sentence and names the return key.
    private func refreshKeys() {
        keys.returnTitle = switch textDocumentProxy.returnKeyType ?? .default {
        case .go: "go"
        case .search, .google, .yahoo: "search"
        case .send: "send"
        case .done: "done"
        case .next: "next"
        case .join: "join"
        default: "return"
        }
        guard keys.shift != .locked else { return }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let trimmed = before.trimmingCharacters(in: .whitespaces)
        let sentenceStart = trimmed.isEmpty || trimmed.hasSuffix("\n")
            || (before.last?.isWhitespace == true && ".?!".contains(trimmed.last ?? " "))
        switch textDocumentProxy.autocapitalizationType ?? .sentences {
        case .none: break
        case .words: keys.shift = before.last?.isWhitespace ?? true ? .once : .off
        case .allCharacters: keys.shift = .once
        default: keys.shift = sentenceStart ? .once : .off
        }
    }

    // MARK: - Showing state

    private func show(_ text: String) {
        message = text
        render()
        messageTask?.cancel()
        messageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.message = nil
            self?.render()
        }
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    private func render() {
        let phase = engine.phase
        let idle = phase == .idle
        if !idle, !keys.isHidden { keys.releaseAll() }
        keys.isHidden = !idle
        listening.isHidden = idle

        switch phase {
        case .idle:
            status.text = message ?? ""
        case .starting:
            listening.mode = .starting
            listening.hint = "Starting the mic…"
        case .listening:
            listening.mode = .listening
            listening.hint = "Tap anywhere when you're done"
        case .transcribing:
            listening.mode = .working
            listening.hint = engine.isModelReady ? "Writing it out…"
                : "Getting the speech model ready.\nThe first time takes up to a minute."
        }

        // Left: Cancel while listening, Undo right after text goes in.
        let canCancel = phase == .starting || phase == .listening
        let canUndo = idle && undoable != nil && message == nil
        sideButton.isHidden = !(canCancel || canUndo)
        sideButton.configuration?.title = canCancel ? "Cancel" : "Undo"

        var mic = UIButton.Configuration.filled()
        mic.cornerStyle = .capsule
        mic.imagePadding = 6
        mic.preferredSymbolConfigurationForImage = .init(pointSize: 15, weight: .semibold)
        mic.contentInsets = .init(top: 0, leading: 16, bottom: 0, trailing: 16)
        mic.baseBackgroundColor = Palette.accent
        mic.baseForegroundColor = .white
        mic.image = UIImage(systemName: canCancel ? "checkmark" : "mic.fill")
        mic.attributedTitle = AttributedString(canCancel ? "Done" : "Talk", attributes: .init([.font: UIFont.systemFont(ofSize: 16, weight: .semibold)]))
        micButton.configuration = mic
        micButton.accessibilityLabel = canCancel ? "Finish dictating" : "Dictate"
        // Dimmed, not disabled: disabling mid-press would lose the touch-up.
        micButton.alpha = phase == .starting || phase == .transcribing ? 0.4 : 1

        updateClock()
    }

    private func updateClock() {
        if engine.phase == .listening {
            tick()
            guard clock == nil else { return }
            clock = .scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        } else {
            clock?.invalidate()
            clock = nil
            if engine.phase != .idle { status.text = "" }
        }
    }

    private func tick() {
        guard let since = engine.listeningSince else { return }
        let seconds = Int(Date().timeIntervalSince(since))
        status.text = String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: - Layout

    private func buildLayout() {
        status.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        status.textColor = .secondaryLabel
        status.numberOfLines = 2
        status.adjustsFontSizeToFitWidth = true
        status.minimumScaleFactor = 0.8

        sideButton.configuration?.baseForegroundColor = .label
        sideButton.configuration?.contentInsets = .init(top: 0, leading: 8, bottom: 0, trailing: 8)
        sideButton.setContentHuggingPriority(.required, for: .horizontal)
        sideButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.engine.phase == .idle { self.undoDictation() } else { self.engine.cancel() }
        }, for: .touchUpInside)

        micButton.setContentHuggingPriority(.required, for: .horizontal)
        micButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        micButton.addAction(UIAction { [weak self] _ in self?.micDown() }, for: .touchDown)
        micButton.addAction(UIAction { [weak self] _ in self?.micUp() }, for: .touchUpInside)
        micButton.addAction(UIAction { [weak self] _ in self?.startedThisPress = false },
                            for: [.touchUpOutside, .touchCancel])
        listening.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)
        keys.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        keys.delegate = self

        let bar = UIStackView(arrangedSubviews: [sideButton, status, micButton])
        bar.spacing = 8
        bar.alignment = .center
        for subview in [bar, keys, listening] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        // Just under required, so it doesn't fight iOS while the keyboard animates.
        let height = view.heightAnchor.constraint(equalToConstant: 268)
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            height,
            bar.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            bar.heightAnchor.constraint(equalToConstant: 40),
            micButton.heightAnchor.constraint(equalToConstant: 38),
            micButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 96),
            sideButton.heightAnchor.constraint(equalToConstant: 40),
        ] + [keys, listening].flatMap { area in [
            area.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 2),
            area.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            area.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            area.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2),
        ] })
        // Letter previews from the top row draw over the bar.
        view.bringSubviewToFront(keys)
        render()
    }
}
