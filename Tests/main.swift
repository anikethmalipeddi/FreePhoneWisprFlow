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
print(failures == 0 ? "\nAll passed" : "\n\(failures) failed")
exit(failures == 0 ? 0 : 1)
