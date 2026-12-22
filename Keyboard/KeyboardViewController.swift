// The keyboard: suggestions and the mic button on top, keys or emoji below.

import UIKit

final class KeyboardViewController: UIInputViewController {
    private let engine = DictationEngine.shared
    private let speller = Speller()
    private lazy var typist = Typist(target: self)
    private let keys = KeysView()
    private let suggestions = SuggestionBar()
    private let listening = ListeningView()
    private let status = UILabel()
    private let sideButton = UIButton(configuration: .plain())
    private let micButton = UIButton(configuration: .filled())
    private let bar = UIStackView()
    // Made when first opened: most typing never needs them.
    private var emoji: EmojiView?
    private var emojiSearch: EmojiSearchBar?
    private var height: NSLayoutConstraint!
    private lazy var barHeight = bar.heightAnchor.constraint(equalToConstant: 36)
    private let haptic = UIImpactFeedbackGenerator(style: .medium)
    private let keyHaptic = UIImpactFeedbackGenerator(style: .light)

    private var clock: Timer?
    private var message: String?
    private var messageTask: Task<Void, Never>?
    /// The last dictated text, while Undo can still remove it.
    private var undoable: String?
    private var startedThisPress = false
    private var nextWords = NextWords()
    private var switches: [Settings.Switch: Bool] = [:]

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        buildLayout()
        speller.warmUp()
        requestSupplementaryLexicon { [speller] in speller.use($0) }
        typist.correction = { [weak self] word, startsSentence in
            guard let self, correctsText else { return nil }
            return speller.guessNow(word, startsSentence: startsSentence, learned: nextWords.learned)?.correction
        }
        typist.onWord = { [weak self] word, previous, _ in self?.learn(word, after: previous) }
        typist.onReject = { [weak self] word in
            guard let self else { return }
            nextWords.learned.insert(word.lowercased())
            nextWords.save(to: learnedWordsFile)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadSettings()
        refreshField()
        refreshKeys()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        connectEngine()
        if hasFullAccess {
            Settings.keyboardSeen = true
            engine.prepare(host: view)
        }
        refreshField()
        refreshKeys()
        render()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // Never leave the mic on behind a closed keyboard.
        engine.cancel()
        keys.releaseAll()
        emoji?.stopDeleting()
        showLetters()
        nextWords.save(to: learnedWordsFile)
        clock?.invalidate()
        clock = nil
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Emoji pictures are the easiest thing to give back.
        guard let emoji, emoji.isHidden else { return }
        emoji.removeFromSuperview()
        self.emoji = nil
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        keys.showsGlobe = needsInputModeSwitchKey
        updateHeight()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        refreshField()
        refreshKeys()
    }

    private func loadSettings() {
        for setting in Settings.Switch.allCases { switches[setting] = setting.isOn }
        nextWords = NextWords.load(from: learnedWordsFile)
        speller.use(yourWords: Settings.yourWords, replacements: Settings.replacements)
        keys.allowsCapsLock = isOn(.capsLock)
        keys.showsPopups = isOn(.characterPreview)
    }

    private func isOn(_ setting: Settings.Switch) -> Bool { switches[setting] ?? true }

    /// Without Full Access there's no shared folder, so it keeps its own.
    private var learnedWordsFile: URL {
        Settings.learnedWordsFile ?? URL.applicationSupportDirectory.appendingPathComponent("learned-words.json")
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
        typist.reset()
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

    /// Off for emails, links, usernames and anywhere an app asks for no correction.
    private var correctsText: Bool {
        textDocumentProxy.autocorrectionType != .no && [.normal, .search].contains(keys.field)
    }

    private func learn(_ word: String, after previous: String?) {
        guard correctsText else { return }
        speller.isWord(word) { [weak self] in self?.nextWords.learn(word, after: previous, isWord: $0) }
    }

    private func choose(_ suggestion: Suggestion) {
        forgetUndo()
        typist.choose(suggestion)
        refreshKeys()
    }

    /// What kind of keyboard this field asks for.
    private func refreshField() {
        let proxy = textDocumentProxy
        let kind = proxy.keyboardType ?? .default
        keys.field = switch kind {
        case .emailAddress: .email
        case .URL: .url
        case .webSearch: .search
        case .twitter: .handle
        case .numberPad, .asciiCapableNumberPad: .numbers
        case .decimalPad: .decimal
        default: .normal
        }
        typist.options = TypingOptions(
            autocorrect: isOn(.autoCorrection), periodShortcut: isOn(.periodShortcut),
            smartPunctuation: isOn(.smartPunctuation) && proxy.smartQuotesType != .no && [.normal, .search].contains(keys.field))
    }

    /// Capitalizes the start of a sentence and names the return key.
    private func refreshKeys() {
        let proxy = textDocumentProxy
        var enter = switch proxy.returnKeyType ?? .default {
        case .go: ReturnKey(title: "go", symbol: "arrow.right", isBlue: true)
        case .search, .google, .yahoo: ReturnKey(title: "search", symbol: "magnifyingglass", isBlue: true)
        case .send: ReturnKey(title: "send", symbol: "arrow.up", isBlue: true)
        case .done: ReturnKey(title: "done", symbol: "checkmark", isBlue: true)
        case .next: ReturnKey(title: "next", symbol: "chevron.right")
        case .join: ReturnKey(title: "join", symbol: "arrow.right", isBlue: true)
        case .route: ReturnKey(title: "route", symbol: "arrow.right", isBlue: true)
        case .continue: ReturnKey(title: "continue", symbol: "chevron.right")
        default: ReturnKey(title: "return", symbol: "return.left")
        }
        if !Palette.isModern, enter.title != "return" { enter.symbol = nil }
        enter.isEnabled = proxy.enablesReturnKeyAutomatically != true || proxy.hasText
        keys.returnKey = emojiSearch == nil ? enter : ReturnKey(title: "done", symbol: "checkmark", isBlue: true)

        refreshShift()
        refreshSuggestions()
    }

    private func refreshShift() {
        guard keys.shift != .locked, !keys.isShiftHeld else { return }
        guard isOn(.autoCapitalization), emojiSearch == nil else { return keys.shift = .off }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let trimmed = before.trimmingCharacters(in: .whitespaces)
        let ending = trimmed.reversed().drop { "\"”’)".contains($0) }.first
        let sentenceStart = trimmed.isEmpty || trimmed.hasSuffix("\n")
            || (before.last?.isWhitespace == true && ".?!".contains(ending ?? " "))
        switch textDocumentProxy.autocapitalizationType ?? .sentences {
        case .none: keys.shift = .off
        case .words: keys.shift = before.last?.isWhitespace ?? true ? .once : .off
        case .allCharacters: keys.shift = .once
        default: keys.shift = sentenceStart ? .once : .off
        }
    }

    private func refreshSuggestions() {
        guard isOn(.predictiveText), correctsText, textDocumentProxy.selectedText?.isEmpty ?? true else {
            suggestions.suggestions = []
            return
        }
        let word = typist.currentWord
        let previous = typist.previousWord
        if word.isEmpty || !typist.isPlainWord {
            // Not in the middle of a word or a link.
            let ready = textBefore.last?.isWhitespace ?? true
            suggestions.suggestions = ready ? nextWords.guesses(after: previous).map { Suggestion(text: capitalized($0), kind: .word) } : []
            return
        }
        // Right after undoing a correction, offer your own spelling first.
        let original = typist.undoableCorrection.flatMap { $0.corrected == word ? $0.typed : nil }
        speller.guess(word, startsSentence: previous == nil, learned: nextWords.learned) { [weak self] guess in
            guard let self, typist.currentWord == word else { return }
            var shown = guess.suggestions
            if !isOn(.autoCorrection) {
                shown = shown.map { Suggestion(text: $0.text, kind: $0.kind == .correction ? .word : $0.kind) }
            }
            if let original { shown = [Suggestion(text: original, kind: .literal)] + shown.filter { $0.kind != .literal }.prefix(2) }
            suggestions.suggestions = shown
        }
    }

    private func capitalized(_ word: String) -> String {
        switch keys.shift {
        case .off: word
        case .once: word.prefix(1).uppercased() + word.dropFirst()
        case .locked: word.uppercased()
        }
    }

    // MARK: - Emoji

    private func showEmoji() {
        endEmojiSearch()
        keys.releaseAll()
        if emoji == nil {
            let page = EmojiView()
            page.delegate = self
            page.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(page)
            NSLayoutConstraint.activate([
                page.topAnchor.constraint(equalTo: view.topAnchor),
                page.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                page.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                page.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])
            emoji = page
        } else {
            emoji?.reload()
        }
        emoji?.isHidden = false
        render()
    }

    private func showLetters() {
        endEmojiSearch()
        emoji?.isHidden = true
        keys.show(.letters)
        refreshKeys()
        render()
    }

    private func startEmojiSearch() {
        emoji?.isHidden = true
        let search = EmojiSearchBar()
        search.onPick = { [weak self] in
            UIDevice.current.playInputClick()
            self?.insertEmoji($0)
        }
        search.onClose = { [weak self] in self?.showEmoji() }
        search.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(search, belowSubview: keys)
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: view.topAnchor),
            search.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            search.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            search.bottomAnchor.constraint(equalTo: keys.topAnchor),
        ])
        emojiSearch = search
        keys.show(.letters)
        refreshKeys()
        render()
    }

    private func endEmojiSearch() {
        emojiSearch?.removeFromSuperview()
        emojiSearch = nil
    }

    private func insertEmoji(_ emoji: String) {
        forgetUndo()
        typist.reset()
        textDocumentProxy.insertText(emoji)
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
        let onEmoji = emoji?.isHidden == false
        keys.isHidden = !idle || onEmoji
        listening.isHidden = idle
        bar.isHidden = onEmoji || emojiSearch != nil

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
        suggestions.isHidden = !idle || canUndo || message != nil
        status.isHidden = !suggestions.isHidden

        var mic = UIButton.Configuration.filled()
        mic.cornerStyle = .capsule
        mic.imagePadding = 6
        mic.preferredSymbolConfigurationForImage = .init(pointSize: 15, weight: .semibold)
        mic.contentInsets = .init(top: 0, leading: canCancel ? 14 : 0, bottom: 0, trailing: canCancel ? 16 : 0)
        mic.baseBackgroundColor = Palette.accent
        mic.baseForegroundColor = .white
        mic.image = UIImage(systemName: canCancel ? "checkmark" : "mic.fill")
        if canCancel {
            mic.attributedTitle = AttributedString("Done", attributes: .init([.font: UIFont.systemFont(ofSize: 16, weight: .semibold)]))
        }
        micButton.configuration = mic
        micButton.accessibilityLabel = canCancel ? "Finish dictating" : "Dictate"
        // Dimmed, not disabled: disabling mid-press would lose the touch-up.
        micButton.alpha = phase == .starting || phase == .transcribing ? 0.4 : 1

        updateClock()
        updateHeight()
    }

    /// The same key size as Apple's. Emoji need a little more room.
    private func updateHeight() {
        let landscape = traitCollection.verticalSizeClass == .compact
        let wanted: CGFloat = landscape ? 192 : emoji?.isHidden == false ? 296 : 250
        if height.constant != wanted { height.constant = wanted }
        barHeight.constant = landscape ? 34 : 36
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
        suggestions.onChoose = { [weak self] in self?.choose($0) }

        for subview in [sideButton, status, suggestions, micButton] { bar.addArrangedSubview(subview) }
        bar.spacing = 6
        bar.alignment = .center
        for subview in [bar, keys, listening] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        // Just under required, so it doesn't fight iOS while the keyboard animates.
        height = view.heightAnchor.constraint(equalToConstant: 250)
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            height,
            bar.topAnchor.constraint(equalTo: view.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -7),
            barHeight,
            suggestions.heightAnchor.constraint(equalToConstant: 34),
            micButton.heightAnchor.constraint(equalToConstant: 34),
            micButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 46),
            sideButton.heightAnchor.constraint(equalToConstant: 34),
        ] + [keys, listening].flatMap { area in [
            area.topAnchor.constraint(equalTo: bar.bottomAnchor),
            area.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            area.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            area.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: 2),
        ] })
        // Letter previews from the top row draw over the bar.
        view.bringSubviewToFront(keys)
        render()
    }
}

// MARK: - Keys

extension KeyboardViewController: KeysViewDelegate {
    func keysViewPressed(_ view: KeysView) {
        // Follows the phone's own Keyboard Feedback sound setting.
        UIDevice.current.playInputClick()
        if isOn(.haptics) { keyHaptic.impactOccurred() }
    }

    func keysView(_ view: KeysView, type text: String) {
        if view.shift == .once, !view.isShiftHeld { view.shift = .off }
        if let emojiSearch {
            emojiSearch.query += text.lowercased()
            return
        }
        forgetUndo()
        typist.type(text)
        refreshKeys()
    }

    func keysView(_ view: KeysView, deleteWord: Bool) {
        if let emojiSearch {
            if emojiSearch.query.isEmpty { showEmoji() } else { emojiSearch.query.removeLast() }
            return
        }
        forgetUndo()
        if deleteWord { typist.deleteWord() } else { typist.delete() }
        refreshKeys()
    }

    func keysViewReturn(_ view: KeysView) {
        if emojiSearch != nil { return showLetters() }
        forgetUndo()
        typist.type("\n")
        refreshKeys()
    }

    func keysViewEmoji(_ view: KeysView) { showEmoji() }

    func keysViewTrackpad(_ view: KeysView) {
        keyHaptic.impactOccurred()
        forgetUndo()
        typist.reset()
    }

    func keysView(_ view: KeysView, moveCursorBy offset: Int) {
        textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
    }
}

extension KeyboardViewController: EmojiViewDelegate {
    func emojiView(_ view: EmojiView, type emoji: String) { insertEmoji(emoji) }
    func emojiViewLetters(_ view: EmojiView) { showLetters() }
    func emojiViewSearch(_ view: EmojiView) { startEmojiSearch() }
    func emojiViewDelete(_ view: EmojiView) {
        forgetUndo()
        typist.delete()
    }
}

extension KeyboardViewController: TextTarget {
    var textBefore: String { textDocumentProxy.documentContextBeforeInput ?? "" }
    var textAfter: String { textDocumentProxy.documentContextAfterInput ?? "" }
    func insert(_ text: String) { textDocumentProxy.insertText(text) }
    func deleteBackward() { textDocumentProxy.deleteBackward() }
}

/// Lets key clicks play.
extension UIInputView: @retroactive UIInputViewAudioFeedback {
    public var enableInputClicksWhenVisible: Bool { true }
}
