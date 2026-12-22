// The emoji page: scrolls sideways, five to a column, like Apple's.

import UIKit

@MainActor
protocol EmojiViewDelegate: AnyObject {
    func emojiView(_ view: EmojiView, type emoji: String)
    func emojiViewDelete(_ view: EmojiView)
    func emojiViewLetters(_ view: EmojiView)
    func emojiViewSearch(_ view: EmojiView)
}

final class EmojiView: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    weak var delegate: EmojiViewDelegate?

    private var groups: [(title: String, icon: String, emoji: [String])] = []
    private let search = UIButton(configuration: .gray())
    private let header = UILabel()
    private let grid: UICollectionView
    private let tabs = UIStackView()
    private var tabButtons: [UIButton] = []
    private let tones = KeyPopup()
    private var toneChoices: [String] = []
    private var toneChoice = 0
    private var deleteTimer: Timer?

    override init(frame: CGRect) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: 46, height: 38.4)
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0
        layout.sectionInset = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 14)
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0.5, alpha: 0.01)

        search.configuration?.title = "Search Emoji"
        search.configuration?.image = UIImage(systemName: "magnifyingglass")
        search.configuration?.imagePadding = 8
        search.configuration?.baseForegroundColor = .secondaryLabel
        search.configuration?.cornerStyle = .large
        search.configuration?.baseBackgroundColor = Palette.searchField
        search.contentHorizontalAlignment = .leading
        search.addAction(UIAction { [weak self] _ in self.map { $0.delegate?.emojiViewSearch($0) } }, for: .touchUpInside)

        header.font = .systemFont(ofSize: 12, weight: .semibold)
        header.textColor = .secondaryLabel

        grid.backgroundColor = .clear
        grid.showsHorizontalScrollIndicator = false
        grid.dataSource = self
        grid.delegate = self
        grid.register(EmojiCell.self, forCellWithReuseIdentifier: "emoji")
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.4
        grid.addGestureRecognizer(hold)

        tabs.distribution = .equalSpacing
        tabs.alignment = .center
        for view in [search, header, grid, tabs, tones] { addSubview(view) }
        reload()
        buildTabs()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Picks up new Frequently Used emoji. Only when the page opens, so they
    /// don't jump around under your finger.
    func reload() {
        groups = [("Frequently Used", "clock", RecentEmoji.top())] + EmojiGroup.all.map { ($0.title, $0.icon, $0.emoji) }
        grid.reloadData()
        grid.setContentOffset(.zero, animated: false)
        highlightTab(0)
    }

    private func buildTabs() {
        func button(_ icon: String, _ label: String, size: CGFloat, action: @escaping () -> Void) -> UIButton {
            let button = UIButton(type: .system)
            button.setImage(icon == "face.smiling" ? .grin(size: size + 2) : UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: size)), for: .normal)
            button.tintColor = .secondaryLabel
            button.accessibilityLabel = label
            button.layer.cornerRadius = 15
            button.widthAnchor.constraint(equalToConstant: 30).isActive = true
            button.heightAnchor.constraint(equalToConstant: 30).isActive = true
            button.addAction(UIAction { _ in action() }, for: .touchUpInside)
            return button
        }
        let letters = UIButton(type: .system)
        letters.setTitle("ABC", for: .normal)
        letters.titleLabel?.font = .systemFont(ofSize: 16)
        letters.tintColor = .label
        letters.widthAnchor.constraint(equalToConstant: 40).isActive = true
        letters.heightAnchor.constraint(equalToConstant: 38).isActive = true
        letters.addAction(UIAction { [weak self] _ in self.map { $0.delegate?.emojiViewLetters($0) } }, for: .touchUpInside)

        tabButtons = groups.enumerated().map { index, group in
            button(group.icon, group.title, size: 15) { [weak self] in self?.jump(to: index) }
        }
        let delete = button("delete.left", "Delete", size: 19) {}
        delete.tintColor = .label
        delete.addAction(UIAction { [weak self] _ in self?.startDeleting() }, for: .touchDown)
        delete.addAction(UIAction { [weak self] _ in self?.stopDeleting() }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        for view in [letters] + tabButtons + [delete] { tabs.addArrangedSubview(view) }
        highlightTab(0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        search.frame = CGRect(x: 8, y: 2, width: width - 16, height: 36)
        header.frame = CGRect(x: 12, y: 42, width: width - 24, height: 18)
        tabs.frame = CGRect(x: 10, y: bounds.height - 40, width: width - 20, height: 38)
        // Five rows, fewer when the phone is sideways.
        let room = max(bounds.height - 62 - 41, 38)
        grid.frame = CGRect(x: 0, y: 62, width: width, height: room)
        let size = CGSize(width: 46, height: (room / (room / 38).rounded(.down)).rounded(.down))
        if let layout = grid.collectionViewLayout as? UICollectionViewFlowLayout, layout.itemSize != size { layout.itemSize = size }
    }

    // MARK: - Grid

    func numberOfSections(in collectionView: UICollectionView) -> Int { groups.count }
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { groups[section].emoji.count }
    func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "emoji", for: path) as! EmojiCell
        cell.label.text = SkinTone.preferred(groups[path.section].emoji[path.item])
        return cell
    }
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        pick(SkinTone.preferred(groups[path.section].emoji[path.item]))
    }
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if let path = grid.indexPathForItem(at: CGPoint(x: grid.contentOffset.x + 40, y: 10)) { highlightTab(path.section) }
    }

    private func pick(_ emoji: String) {
        UIDevice.current.playInputClick()
        RecentEmoji.use(emoji)
        delegate?.emojiView(self, type: emoji)
    }

    private func jump(to section: Int) {
        guard let place = grid.layoutAttributesForItem(at: IndexPath(item: 0, section: section)) else { return }
        let end = max(grid.contentSize.width - grid.bounds.width, 0)
        grid.setContentOffset(CGPoint(x: min(place.frame.minX - 6, end), y: 0), animated: false)
        highlightTab(section)
    }

    private func highlightTab(_ index: Int) {
        guard index < groups.count else { return }
        header.text = groups[index].title.uppercased()
        for (i, button) in tabButtons.enumerated() {
            button.backgroundColor = i == index ? .systemFill : .clear
            button.tintColor = i == index ? .label : .secondaryLabel
        }
    }

    // MARK: - Skin tones and delete

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        let point = gesture.location(in: self)
        switch gesture.state {
        case .began:
            guard let path = grid.indexPathForItem(at: gesture.location(in: grid)), let cell = grid.cellForItem(at: path) else { return }
            let emoji = groups[path.section].emoji[path.item]
            guard let choices = SkinTone.choices(for: emoji) else { return }
            toneChoices = choices
            toneChoice = choices.firstIndex(of: SkinTone.preferred(emoji)) ?? 0
            let frame = cell.convert(cell.bounds, to: self)
            tones.showChoices(choices, base: toneChoice, over: frame, in: bounds.width, room: frame.minY)
            bringSubviewToFront(tones)
        case .changed:
            guard !toneChoices.isEmpty, let choice = tones.choice(at: point.x), choice != toneChoice else { return }
            toneChoice = choice
            tones.select(choice)
        case .ended:
            guard !toneChoices.isEmpty else { return }
            let emoji = toneChoices[toneChoice]
            SkinTone.remember(emoji)
            endTones()
            grid.reloadData()
            pick(emoji)
        default: endTones()
        }
    }

    private func endTones() {
        tones.hide()
        toneChoices = []
    }

    private func startDeleting() {
        UIDevice.current.playInputClick()
        delegate?.emojiViewDelete(self)
        deleteTimer?.invalidate()
        deleteTimer = .scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.deleteTimer = .scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                    MainActor.assumeIsolated { if let self { self.delegate?.emojiViewDelete(self) } }
                }
            }
        }
    }

    func stopDeleting() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }
}

final class EmojiCell: UICollectionViewCell {
    let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 31)
        label.textAlignment = .center
        contentView.addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = contentView.bounds
    }
    override var accessibilityLabel: String? { get { label.text } set {} }
    override var isAccessibilityElement: Bool { get { true } set {} }
}

/// Results while you type a search, in place of the suggestions.
final class EmojiSearchBar: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    var onPick: ((String) -> Void)?
    var onClose: (() -> Void)?
    var query = "" { didSet { refresh() } }

    private var results: [String] = []
    private let field = UILabel()
    private let close = UIButton(type: .system)
    private let grid: UICollectionView

    override init(frame: CGRect) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: 42, height: 38)
        layout.minimumLineSpacing = 0
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)
        field.font = .systemFont(ofSize: 16)
        field.lineBreakMode = .byTruncatingHead
        close.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        close.tintColor = .secondaryLabel
        close.accessibilityLabel = "Close search"
        close.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
        grid.backgroundColor = .clear
        grid.showsHorizontalScrollIndicator = false
        grid.dataSource = self
        grid.delegate = self
        grid.register(EmojiCell.self, forCellWithReuseIdentifier: "emoji")
        for view in [field, grid, close] { addSubview(view) }
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func refresh() {
        field.text = query.isEmpty ? "Search Emoji" : query
        field.textColor = query.isEmpty ? .secondaryLabel : .label
        results = EmojiGroup.search(query)
        grid.reloadData()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let text = min(max(field.intrinsicContentSize.width + 10, 60), bounds.width * 0.4)
        field.frame = CGRect(x: 14, y: 0, width: text, height: bounds.height)
        close.frame = CGRect(x: bounds.width - 40, y: 0, width: 40, height: bounds.height)
        grid.frame = CGRect(x: field.frame.maxX, y: (bounds.height - 38) / 2, width: close.frame.minX - field.frame.maxX, height: 38)
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { results.count }
    func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "emoji", for: path) as! EmojiCell
        cell.label.text = SkinTone.preferred(results[path.item])
        return cell
    }
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        let emoji = SkinTone.preferred(results[path.item])
        RecentEmoji.use(emoji)
        onPick?(emoji)
    }
}

/// The emoji you use most, most used first.
enum RecentEmoji {
    private static let key = "emojiUses"
    private static var store: UserDefaults { AppGroup.defaults ?? .standard }

    static func use(_ emoji: String) {
        var uses = store.dictionary(forKey: key) as? [String: Double] ?? [:]
        // Older uses fade, so the list follows what you use now.
        for (emoji, count) in uses { uses[emoji] = count * 0.98 }
        uses[emoji, default: 0] += 1
        if uses.count > 80 { uses = uses.filter { $0.value > 0.2 } }
        store.set(uses, forKey: key)
    }

    static func top() -> [String] {
        let uses = store.dictionary(forKey: key) as? [String: Double] ?? [:]
        let yours = uses.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
        return Array((yours + EmojiGroup.starters.filter { !yours.contains($0) }).prefix(30))
    }
}

/// Remembers the skin tone you picked for each emoji.
enum SkinTone {
    private static let key = "emojiTones"
    private static let tones = ["🏻", "🏼", "🏽", "🏾", "🏿"]
    private static var store: UserDefaults { AppGroup.defaults ?? .standard }

    private static func plain(_ emoji: String) -> String {
        String(String.UnicodeScalarView(emoji.unicodeScalars.filter { !$0.properties.isEmojiModifier && $0.value != 0xFE0F }))
    }

    /// nil when the emoji has no skin tones.
    static func choices(for emoji: String) -> [String]? {
        let scalars = Array(emoji.unicodeScalars)
        guard scalars.first?.properties.isEmojiModifierBase == true,
              scalars.filter(\.properties.isEmojiModifierBase).count == 1 else { return nil }
        return [emoji] + tones.map { tone in
            var view = String.UnicodeScalarView()
            view.append(scalars[0])
            view.append(contentsOf: tone.unicodeScalars)
            // The tone replaces the "draw as emoji" mark.
            view.append(contentsOf: scalars.dropFirst().drop { $0.value == 0xFE0F })
            return String(view)
        }
    }

    static func preferred(_ emoji: String) -> String {
        (store.dictionary(forKey: key) as? [String: String])?[plain(emoji)] ?? emoji
    }

    static func remember(_ emoji: String) {
        var saved = store.dictionary(forKey: key) as? [String: String] ?? [:]
        saved[plain(emoji)] = emoji
        store.set(saved, forKey: key)
    }
}
