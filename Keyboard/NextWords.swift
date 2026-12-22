// Guesses the next word. Starts from a short list of common pairs and learns
// yours as you type. What it learns stays in a file on the phone.

import Foundation

struct NextWords: Codable, Equatable {
    /// Words to never correct, because you typed them on purpose.
    var learned: Set<String> = []
    private var pairs: [String: [String: Int]] = [:]
    private var seen: [String: Int] = [:]

    init() {}

    /// `previous` is nil at the start of a sentence.
    func guesses(after previous: String?) -> [String] {
        let key = previous.map(Self.key) ?? ""
        let yours = (pairs[key] ?? [:]).filter { $0.value > 1 }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
        var words: [String] = []
        for word in yours + (Self.common[key] ?? []) + (key.isEmpty ? [] : ["the", "I", "and"]) where !words.contains(word) && word != key {
            words.append(word)
        }
        return Array(words.prefix(3))
    }

    mutating func learn(_ word: String, after previous: String?, isWord: Bool) {
        guard word.count < 25 else { return }
        let key = previous.map(Self.key) ?? ""
        pairs[key, default: [:]][word, default: 0] += 1
        if pairs[key]!.count > 40 { pairs[key] = pairs[key]!.filter { $0.value > 1 } }
        if pairs.count > 4000 { pairs = pairs.filter { $0.value.values.contains { $0 > 1 } } }
        // Typed the same unknown word three times? It's a word.
        if !isWord {
            let lower = Self.key(word)
            seen[lower, default: 0] += 1
            if seen[lower]! >= 3 { learned.insert(lower); seen[lower] = nil }
            if seen.count > 500 { seen = seen.filter { $0.value > 1 } }
        }
    }

    private static func key(_ word: String) -> String {
        word.lowercased().replacingOccurrences(of: "’", with: "'")
    }

    // MARK: - Saving

    static func load(from file: URL) -> NextWords {
        (try? JSONDecoder().decode(NextWords.self, from: Data(contentsOf: file))) ?? NextWords()
    }

    func save(to file: URL) {
        try? JSONEncoder().encode(self).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: - Before it knows you

    private static let common: [String: [String]] = {
        var table: [String: [String]] = [:]
        for line in starters.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
            for key in parts[0].split(separator: ",") { table[String(key)] = parts[1].split(separator: "|").map(String.init) }
        }
        table[""] = ["I", "The", "I'm"]
        return table
    }()

    private static let starters = """
    i:have|am|was
    i'm:not|going|so
    i'll:be|let|get
    i've:been|got|never
    i'd:be|like|love
    you:are|can|have
    you're:not|going|welcome
    we:are|can|have
    we're:going|not|all
    they:are|have|were
    they're:not|going|all
    he:is|was|has
    he's:not|going|a
    she:is|was|has
    she's:not|going|a
    it:is|was|would
    it's:not|a|going
    that:is|I|was
    that's:what|a|not
    this:is|week|one
    there:is|are|was
    there's:a|no|nothing
    what:is|are|do
    what's:up|the|going
    when:you|I|are
    where:are|is|do
    who:is|are|was
    why:are|not|do
    how:are|do|much
    the:same|best|first
    a:good|lot|few
    an:hour|idea|email
    my:mom|phone|dad
    your:phone|house|name
    our:house|own|first
    his:name|own|phone
    her:name|own|phone
    their:own|house|first
    to:be|the|get
    of:the|my|course
    in:the|a|my
    on:the|my|a
    at:the|home|work
    for:the|you|me
    with:you|the|me
    from:the|my|work
    about:it|the|that
    by:the|then|myself
    and:I|the|then
    or:not|something|just
    but:I|it|not
    so:much|I|good
    if:you|I|it
    because:I|of|it
    then:I|we|you
    than:I|the|you
    as:well|a|soon
    is:a|the|it
    are:you|we|they
    am:I|not|going
    was:a|the|just
    were:you|the|going
    be:there|a|able
    been:a|there|so
    have:a|to|you
    has:been|a|to
    had:a|to|been
    do:you|it|not
    does:it|that|not
    did:you|it|not
    don't:know|have|want
    doesn't:matter|have|work
    didn't:know|get|even
    can't:wait|do|believe
    can:you|I|we
    could:you|be|have
    would:be|you|like
    should:be|I|we
    will:be|you|do
    won't:be|let|work
    want:to|me|a
    wanna:go|do|come
    gonna:be|go|get
    need:to|a|help
    like:that|a|this
    love:you|it|that
    know:what|if|how
    think:so|I|it
    see:you|if|what
    let:me|you|it
    let's:go|do|get
    get:a|it|the
    got:it|a|to
    go:to|back|home
    going:to|on|back
    come:over|back|to
    coming:over|back|home
    make:sure|it|a
    take:a|care|it
    tell:me|them|him
    talk:to|about|later
    call:me|you|him
    text:me|you|him
    send:me|it|you
    give:me|you|it
    look:at|like|good
    looks:like|good|great
    feel:like|better|free
    sounds:good|like|great
    thank:you|God|goodness
    thanks:for|so|I
    good:morning|night|luck
    happy:birthday|to|for
    great:day|job|time
    right:now|there|back
    just:got|a|wanted
    really:good|like|want
    very:much|good|nice
    much:better|more|for
    more:than|of|time
    all:the|of|good
    some:of|more|time
    any:of|other|time
    no:problem|worries|I
    not:sure|a|going
    yeah:I|it's|that
    yes:I|please|it
    ok,okay:I|so|sounds
    oh:my|no|yeah
    hey:how|what|can
    hi:how|there|I
    hello:how|there|my
    please:let|send|call
    sorry:for|I|about
    lol:I|that|yeah
    haha:I|yeah|that
    last:night|week|time
    next:week|time|year
    one:of|day|more
    two:of|weeks|days
    first:time|day|of
    long:time|as|day
    every:day|time|single
    today:I|is|and
    tomorrow:morning|night|at
    tonight:I|and|at
    morning:I|and|to
    time:to|I|for
    day:I|of|and
    work:on|today|tomorrow
    home:from|and|now
    here:is|and|for
    out:of|to|for
    up:to|with|and
    back:to|home|in
    over:the|there|here
    after:work|the|I
    before:I|the|we
    until:the|I|then
    while:I|you|we
    me:know|and|to
    him:to|and|I
    them:to|and|I
    us:to|know|and
    too:much|I|late
    also:I|the|a
    still:have|going|there
    already:have|got|did
    never:mind|been|had
    always:be|have|the
    maybe:I|we|it
    pick:up|me|it
    """
}
