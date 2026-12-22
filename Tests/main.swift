// Quick checks for the parts that don't need an iPhone. Run ./Tests/run.sh
import Foundation

var failures = 0
func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
    if actual == expected { print("ok    \(name)") } else {
        failures += 1
        print("FAIL  \(name)\n        got      \(String(reflecting: actual))\n        expected \(String(reflecting: expected))")
    }
}
let clean = { (s: String) in TextCleanup.clean(s) }
expect(clean("Um, I think we should go."), "I think we should go.", "leading um")
expect(clean("Uh, so we should, uh, go."), "So we should go.", "um mid-sentence")
expect(clean("Uh-huh, the umbrella hummed."), "Uh-huh, the umbrella hummed.", "real words kept")
expect(clean("Yes. Um, but not today."), "Yes. But not today.", "capital after removed um")
expect(clean("Umm."), "", "only filler")
expect(clean("Well, um."), "Well.", "trailing um")
expect(clean("Well um."), "Well.", "trailing um, no comma")
expect(clean("Yes. Um. But not today."), "Yes. But not today.", "um as its own sentence")
expect(clean("Hi Sam. New line. How are you?"), "Hi Sam.\nHow are you?", "spoken new line")
expect(clean("We launched a new line of shoes."), "We launched a new line of shoes.", "new line as ordinary words")
expect(clean("It costs 3.5 dollars at example.com today."), "It costs 3.5 dollars at example.com today.", "decimals and domains")
expect(clean("Hey, um, are we on? I might be, uh, 10 minutes late."), "Hey, are we on? I might be 10 minutes late.", "commas around um")
expect(clean("The meeting moved to 3.30 on Thursday."), "The meeting moved to 3:30 on Thursday.", "time before a day")
expect(clean("See you at 7.45."), "See you at 7:45.", "time after at")
expect(clean("It closed at 3.30 percent and rose to 3.50 dollars."), "It closed at 3.30 percent and rose to 3.50 dollars.", "decimals are not times")
let rules = TextCleanup.parseReplacements("cooper netties = Kubernetes\n\nbad line\nc sharp = C$1\\")
expect(rules.count, 2, "word list parsing")
expect(TextCleanup.clean("I use Cooper netties and C sharp.", replacements: rules), "I use Kubernetes and C$1\\.", "word replacement")
expect(TextCleanup.clean("iphone is here", replacements: TextCleanup.parseReplacements("iphone = iPhone")), "iPhone is here", "replacement keeps its case")

expect(TextCleanup.fit("Hello.", before: nil, after: nil), "Hello.", "empty message")
expect(TextCleanup.fit("And then the store.", before: "I went home", after: nil), " and then the store.", "continue typed text")
expect(TextCleanup.fit("The store.", before: "I went to ", after: nil), "the store.", "continue after a space")
expect(TextCleanup.fit("John said hi.", before: "I think", after: nil), " John said hi.", "names keep capital")
expect(TextCleanup.fit("I'm late.", before: "Sorry,", after: nil), " I'm late.", "I keeps capital")
expect(TextCleanup.fit("The end.", before: "Done.", after: nil), " The end.", "new sentence")
expect(TextCleanup.fit("Really big.", before: "a ", after: " dog"), "really big", "insert mid-sentence")
expect(TextCleanup.fit("The dog", before: "(", after: nil), "the dog", "after a bracket")
expect(TextCleanup.fit("Next.", before: "Hi\n", after: nil), "Next.", "after a line break")

for rate in [48_000.0, 44_100, 24_000, 16_000] {
    let tone = (0..<Int(rate * 2)).map { Float(sin(2 * .pi * 440 * Double($0) / rate)) * 0.5 }
    let resampler = Resampler(inputRate: rate)!
    var out: [Float] = []
    for start in stride(from: 0, to: tone.count, by: 4096) { out += resampler.process(Array(tone[start..<min(start + 4096, tone.count)])) }
    out += resampler.finish()
    let crossings = zip(out, out.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count
    expect(abs(out.count - 32_000) < 200, true, "\(Int(rate)) Hz: length (\(out.count))")
    expect(abs(crossings - 880) <= 3, true, "\(Int(rate)) Hz: pitch (\(crossings / 2) Hz)")
    expect(abs(Loudness.rms(out) - 0.3535) < 0.01, true, "\(Int(rate)) Hz: loudness")
}
expect(Resampler(inputRate: 0) == nil, true, "0 Hz rejected")
expect(Loudness.peak([Float](repeating: 0.0005, count: 16_000)) < Loudness.silence, true, "silence detected")
expect(Loudness.peak([Float](repeating: 0, count: 30_000) + [Float](repeating: 0.02, count: 2_000)) > Loudness.silence, true, "short word detected")

// MARK: - Autocorrect

/// Answers copied from iOS's spelling checker.
struct FakeSpelling: SpellingSource {
    static let words: Set<String> = ["the", "that", "what", "hello", "hey", "you", "work", "going", "tomorrow", "because", "just",
                                     "lol", "gonna", "ill", "id", "were", "well", "is", "it", "so", "a", "i", "and", "we", "on", "dinner", "wont", "cant"]
    static let near = [
        "teh": ["the", "ten", "tea"], "becuase": ["because"], "helli": ["hello", "he'll", "celli"], "yoi": ["you", "moi", "yogi"],
        "rhe": ["the", "she", "he"], "thst": ["that", "test", "thot"], "wprk": ["work", "wrk"], "gping": ["going", "ping", "gaping"],
        "tomor": ["tumor", "Toro", "motor"], "monday": ["Monday"], "hel": ["hey", "her", "hello"], "jsut": ["just", "jut"],
        "adn": ["and", "add"], "wexley": ["annexed"], "shaan": ["Shawn"], "marrin": ["Marvin"], "okayy": ["okay"], "ill": ["I'll", "all"], "iphone": ["iPhone", "phone"],
    ]
    static let longer = ["tomor": ["tomorrow", "tomorrow's"], "hel": ["hello", "help", "helps"], "hey": ["heyday"], "wha": ["what", "whatever"]]
    func isWord(_ word: String) -> Bool { Self.words.contains(word) }
    func guesses(for word: String) -> [String] { Self.near[word] ?? [] }
    func completions(of word: String) -> [String] { Self.longer[word] ?? [] }
}
func fix(_ word: String, start: Bool = false, learned: Set<String> = [], shortcuts: [String: String] = [:]) -> String? {
    WordGuesser.guess(for: word, startsSentence: start, source: FakeSpelling(), learned: learned, shortcuts: shortcuts).correction
}
for (typed, meant) in [("teh", "the"), ("becuase", "because"), ("helli", "hello"), ("yoi", "you"), ("rhe", "the"), ("thst", "that"),
                       ("wprk", "work"), ("gping", "going"), ("monday", "Monday"), ("jsut", "just"), ("adn", "and"),
                       ("dont", "don't"), ("im", "I'm"), ("i", "I"), ("cant", "can't"), ("TEH", "THE"), ("iphone", "iPhone")] {
    expect(fix(typed), meant, "\(typed) becomes \(meant)")
}
expect(fix("Teh", start: true), "The", "keeps the capital")
for word in ["lol", "gonna", "ill", "id", "were", "hello", "hel", "xqzt", "wexley", "shaan", "okayy", "tomor", "sus", "tmrw"] { expect(fix(word), nil, "\(word) is left alone") }
expect(fix("Wexley"), nil, "a name is left alone")
expect(fix("marrin"), nil, "one name is never turned into another")
expect(fix("Teh"), nil, "a capital in the middle of a sentence is a name")
expect(fix("teh", learned: ["teh"]), nil, "a learned word is left alone")
expect(fix("rohan", shortcuts: ["rohan": "Rohan"]), "Rohan", "a contact's name gets its capital")
expect(fix("Fasho", start: true, shortcuts: ["fasho": "fasho"]), nil, "your word keeps its capital")
expect(fix("omw", shortcuts: ["omw": "On my way!"]), "On my way!", "text replacement")
expect(WordGuesser.guess(for: "Hel", startsSentence: true, source: FakeSpelling()).suggestions.map(\.text), ["Hel", "Hello", "Help"], "suggestions while typing")

// MARK: - Typing

final class FakeField: TextTarget {
    var textBefore = "", textAfter = ""
    func insert(_ text: String) { textBefore += text }
    func deleteBackward() { _ = textBefore.popLast() }
}
/// Types each character. "<" is Delete.
func typed(_ keys: String, options: TypingOptions = TypingOptions(), then: (Typist) -> Void = { _ in }) -> String {
    let field = FakeField(), typist = Typist(target: field)
    typist.options = options
    typist.correction = { fix($0, start: $1) }
    for key in keys { key == "<" ? typist.delete() : typist.type(String(key)) }
    then(typist)
    return field.textBefore
}
expect(typed("teh dinner "), "the dinner ", "corrects on space")
expect(typed("is it teh?"), "is it the?", "corrects on punctuation")
expect(typed("so  we"), "so. we", "double space makes a period")
expect(typed("dont "), "don’t ", "curly apostrophe")
expect(typed("\"so\" a--a"), "“so” a—a", "smart quotes and dash")
expect(typed("teh@thst.com "), "teh@thst.com ", "email left alone")
expect(typed("thst.teh "), "that.teh ", "after a dot left alone")
var plain = TypingOptions(); plain.autocorrect = false; plain.periodShortcut = false; plain.smartPunctuation = false
expect(typed("teh  \"a\"", options: plain), "teh  \"a\"", "everything switched off")
expect(typed("so tomor") { $0.choose(Suggestion(text: "tomorrow", kind: .word)); $0.type(".") }, "so tomorrow.", "suggestion, then a period")
expect(typed("so tomor") { $0.choose(Suggestion(text: "tomorrow", kind: .word)); $0.type(" "); $0.type("a") }, "so tomorrow a", "no double space after a suggestion")
expect(typed("so ") { $0.choose(Suggestion(text: "good", kind: .word)) }, "so good ", "next-word suggestion")
expect(typed("so teh <") { expect($0.undoableCorrection?.typed, "teh", "remembers your spelling"); $0.choose(Suggestion(text: "teh", kind: .literal)) },
       "so teh ", "Delete brings your spelling back")
/// Types with a correction that always turns "rohan" into "roman".
func retyped(_ keys: String) -> String {
    let field = FakeField(), typist = Typist(target: field)
    var learned: Set<String> = []
    typist.correction = { word, _ in word == "rohan" && !learned.contains(word) ? "roman" : nil }
    typist.onReject = { learned.insert($0) }
    for key in keys { key == "<" ? typist.delete() : typist.type(String(key)) }
    return field.textBefore
}
expect(retyped("rohan <<<<<<rohan rohan "), "rohan rohan ", "typing it again keeps it")
expect(retyped("rohan rohan "), "roman roman ", "not deleted, still corrected")
expect(typed("so good day") { $0.deleteWord(); $0.deleteWord() }, "so ", "delete by word")

var next = NextWords()
expect(next.guesses(after: "thank").first, "you", "common next word")
expect(next.guesses(after: nil).count, 3, "sentence starters")
for _ in 0..<2 { next.learn("Sam", after: "thank", isWord: true) }
expect(next.guesses(after: "Thank").first, "Sam", "learns your pairs")
for _ in 0..<2 { next.learn("yeet", after: "to", isWord: false) }
expect(next.learned.contains("yeet"), true, "learns a new word after two times")
let saved = FileManager.default.temporaryDirectory.appendingPathComponent("next-words-test.json")
next.save(to: saved)
expect(NextWords.load(from: saved), next, "saves and loads")
try? FileManager.default.removeItem(at: saved)

print(failures == 0 ? "\nAll passed" : "\n\(failures) failed")
exit(failures == 0 ? 0 : 1)
