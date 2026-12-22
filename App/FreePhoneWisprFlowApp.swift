// The app does what a keyboard isn't allowed to: ask for the microphone and
// download the speech model. After setup it doesn't need to be running.

import AVFAudio
import FluidAudio
import SwiftUI

@main
struct FreePhoneWisprFlowApp: App {
    var body: some Scene {
        WindowGroup { SetupView() }
    }
}

@MainActor
@Observable
final class Setup {
    enum Model: Equatable { case missing, downloading(Double), ready, failed(String) }

    var mic = AVAudioApplication.shared.recordPermission
    var model: Model = SpeechModel.isDownloaded ? .ready : .missing
    var keyboardOn = Settings.keyboardSeen

    var isDone: Bool { mic == .granted && model == .ready && keyboardOn }

    func refresh() {
        mic = AVAudioApplication.shared.recordPermission
        keyboardOn = Settings.keyboardSeen
    }

    func allowMic() async {
        if mic == .undetermined {
            _ = await AVAudioApplication.requestRecordPermission()
            refresh()
        } else {
            openSettings()
        }
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func download() async {
        if case .downloading = model { return }
        guard var folder = SpeechModel.folder else {
            model = .failed("This build is missing its App Group. Check Signing & Capabilities in Xcode.")
            return
        }
        model = .downloading(0)
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        do {
            let parent = folder.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            try await AsrModels.download(to: folder, version: SpeechModel.version) { progress in
                Task { @MainActor [weak self] in
                    guard let self, case .downloading = self.model else { return }
                    self.model = .downloading(progress.fractionCompleted)
                }
            }
            // It can always be downloaded again, so keep it out of iCloud backups.
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
            model = SpeechModel.isDownloaded ? .ready : .failed("The download was incomplete.")
        } catch {
            model = .failed(error.localizedDescription)
        }
    }
}

struct SetupView: View {
    @State private var setup = Setup()
    @State private var tryout = ""
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    step("Microphone", done: setup.mic == .granted,
                         detail: setup.mic == .denied ? "Turned off. Allow it in Settings." : "Only on while you dictate.") {
                        Button(setup.mic == .denied ? "Settings" : "Allow") { Task { await setup.allowMic() } }
                    }
                    modelStep
                    step("Keyboard", done: setup.keyboardOn,
                         detail: "In Settings, tap Keyboards, then turn on FreePhoneWisprFlow and Allow Full Access.") {
                        Button("Settings") { setup.openSettings() }
                    }
                } header: {
                    Text(setup.isDone ? "Ready to use" : "Set up")
                } footer: {
                    Text("Full Access lets the keyboard reach the speech model in this app. Your voice and text stay on this iPhone.")
                }

                Section {
                    TextField("Tap here, switch keyboards, tap the mic", text: $tryout, axis: .vertical)
                        .lineLimit(3...8)
                } header: {
                    Text("Try it")
                } footer: {
                    Text("Hold the globe key to switch keyboards. The first dictation can take up to a minute while iOS prepares the model.")
                }

                Section {
                    NavigationLink("Keyboard settings") { KeyboardSettingsView() }
                    NavigationLink("Names and slang") {
                        WordListView(title: "Names and slang", note: "One per line. Autocorrect leaves these alone and suggests them as you type.",
                                     example: "Rohan\nfasho", text: Settings.yourWords) { Settings.yourWords = $0 }
                    }
                    NavigationLink("Words it gets wrong") {
                        WordListView(title: "Words it gets wrong", note: "For dictation. One per line: what it hears = what you want typed.",
                                     example: "cooper netties = Kubernetes", text: Settings.replacements) { Settings.replacements = $0 }
                    }
                }
            }
            .navigationTitle("FreePhoneWisprFlow")
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { setup.refresh() } }
        .onChange(of: tryout) { setup.refresh() }
    }

    @ViewBuilder private var modelStep: some View {
        switch setup.model {
        case .missing:
            step("Speech model", done: false, detail: "One download, about 450 MB. Works offline after that.") {
                Button("Download") { Task { await setup.download() } }
            }
        case .downloading(let fraction):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Speech model")
                    Spacer()
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                ProgressView(value: fraction)
                Text("Keep FreePhoneWisprFlow open until this finishes.").font(.footnote).foregroundStyle(.secondary)
            }
        case .ready:
            step("Speech model", done: true, detail: "Downloaded.") { EmptyView() }
        case .failed(let reason):
            step("Speech model", done: false, detail: "Download stopped: \(reason)") {
                Button("Try again") { Task { await setup.download() } }
            }
        }
    }

    private func step(_ title: String, done: Bool, detail: String, @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Color.green : .secondary)
                .imageScale(.large)
                .accessibilityLabel(done ? "Done" : "Not done")
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if !done { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            if !done { action().buttonStyle(.bordered).buttonBorderShape(.capsule) }
        }
    }
}

struct KeyboardSettingsView: View {
    @State private var isOn = Dictionary(uniqueKeysWithValues: Settings.Switch.allCases.map { ($0, $0.isOn) })
    @State private var askingToReset = false

    var body: some View {
        List {
            Section {
                toggle("Auto-Capitalization", .autoCapitalization)
                toggle("Auto-Correction", .autoCorrection)
                toggle("Predictive Text", .predictiveText)
                toggle("Smart Punctuation", .smartPunctuation)
                toggle("Enable Caps Lock", .capsLock)
                toggle("Character Preview", .characterPreview)
                toggle("“.” Shortcut", .periodShortcut)
            } footer: {
                Text("Double tapping the space bar will insert a period followed by a space.")
            }
            Section {
                toggle("Haptic", .haptics)
            } header: {
                Text("Keyboard Feedback")
            } footer: {
                Text("Key clicks follow Settings › Sounds & Haptics › Keyboard Feedback.")
            }
            Section {
                Button("Reset Keyboard Dictionary", role: .destructive) { askingToReset = true }
            } footer: {
                Text("Forgets the words the keyboard learned from your typing. They're only stored on this iPhone.")
            }
        }
        .navigationTitle("Keyboard settings")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Forget every word the keyboard has learned?", isPresented: $askingToReset, titleVisibility: .visible) {
            Button("Reset Dictionary", role: .destructive) {
                if let file = Settings.learnedWordsFile { try? FileManager.default.removeItem(at: file) }
            }
        }
    }

    private func toggle(_ title: String, _ setting: Settings.Switch) -> some View {
        Toggle(title, isOn: Binding { isOn[setting] ?? true } set: { isOn[setting] = $0; setting.isOn = $0 })
    }
}

struct WordListView: View {
    let title: String, note: String, example: String
    @State var text: String
    let save: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(note)
                .font(.subheadline).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.body.monospaced())
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(example)
                            .font(.body.monospaced()).foregroundStyle(.tertiary)
                            .padding(.horizontal, 5).padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                }
        }
        .padding()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: text) { save(text) }
    }
}
