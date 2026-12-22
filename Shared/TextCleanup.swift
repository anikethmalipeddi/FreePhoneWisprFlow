// Turns a raw transcript into something you'd have typed.

import Foundation

enum TextCleanup {
    struct Replacement: Equatable { let heard: String, typed: String }

    /// Parses the app's word list. Lines without "=" are ignored.
    static func parseReplacements(_ list: String) -> [Replacement] {
        list.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
            return Replacement(heard: parts[0], typed: parts[1])
        }
    }

    /// Removes filler sounds, applies spoken line breaks and the user's words.
    static func clean(_ raw: String, replacements: [Replacement] = []) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let startedUpper = text.first?.isUppercase ?? false

        // "um," "uh" "erm" as whole words; leaves "uh-huh" and "umbrella".
        let filler = #"(?<![\w'-])(?:u+m+|u+h+m*|e+r+m+|h+m+)(?![\w'-])"#
        // Mid-sentence, both commas go too: "might be, uh, late" -> "might be
        // late". After an opening word they stay: "Hey, um, are" -> "Hey, are".
        text = replace(#"([^\s.?!]\s+[^\s,.?!]+),\s*"# + filler + #",\s*"#, in: text, with: "$1 ")
        text = replace(filler + #"[,…]*\s*"#, in: text, with: "")
        // Punctuation left dangling by a removed filler: "so, , yes" / "well, ."
        text = replace(#",(?:\s*,)+"#, in: text, with: ",")
        text = replace(#",\s*([.?!])"#, in: text, with: "$1")
        // A filler that was its own sentence: "Yes. Um. But" / "Well um."
        text = replace(#"([.?!])\s+\.(?!\.)"#, in: text, with: "$1")
        text = replace(#"\s+\.(?=\s|$)"#, in: text, with: ".")
        text = replace(#"^[\s,.]+"#, in: text, with: "")

        // The model writes some times as "3.30". Fix it where it's clearly a time.
        let time = #"\b(1[0-2]|[1-9])\.([0-5]\d)\b(?!\.\d)"#
        text = replace(time + #"(?=\s*(?:[ap]\.?m\b|today|tonight|tomorrow|(?:on|this|next)\s+(?:mon|tues|wednes|thurs|fri|satur|sun)day))"#,
                       in: text, with: "$1:$2")
        text = replace(#"\bat "# + time + #"(?=[.,?!]?(?:\s|$))(?!\s*(?:percent|dollars|bucks|million|billion|miles|seconds))"#, in: text, with: "at $1:$2")

        // Only when said as its own phrase ("Hi Sam. New line. How are you?"),
        // so "a new line of shoes" is left alone.
        text = replace(#"(^|[.,?!])\s*new paragraph[.,!]\s*"#, in: text, with: "$1\n\n")
        text = replace(#"(^|[.,?!])\s*new line[.,!]\s*"#, in: text, with: "$1\n")
        text = replace(#"(^|[.,?!])\s*new (?:line|paragraph)$"#, in: text, with: "$1\n")

        for rule in replacements {
            let pattern = #"(?<!\w)"# + NSRegularExpression.escapedPattern(for: rule.heard) + #"(?!\w)"#
            text = replace(pattern, in: text, with: NSRegularExpression.escapedTemplate(for: rule.typed))
        }

        // A removed "Um," at the start leaves a lowercase first word.
        if startedUpper, let first = text.first, first.isLowercase,
           !replacements.contains(where: { text.hasPrefix($0.typed) }) {
            text = first.uppercased() + text.dropFirst()
        }
        // The same after a sentence end: "Yes. Um, but" -> "Yes. But".
        return capitalizeSentences(text).trimmingCharacters(in: .whitespaces)
    }

    /// Adjusts spacing, the first capital and the last period so the text
    /// continues whatever is already in the message.
    static func fit(_ text: String, before: String?, after: String?) -> String {
        var text = text
        let before = before ?? "", after = after ?? ""
        let trimmedBefore = before.trimmingCharacters(in: .whitespaces)

        let midSentence = !(trimmedBefore.last.map { ".?!:\n…".contains($0) } ?? true)
        if midSentence { text = lowercaseCommonFirstWord(text) }

        if let next = after.first(where: { !$0.isWhitespace }), next.isLetter, next.isLowercase,
           text.hasSuffix("."), !text.hasSuffix("..") {
            text.removeLast()
        }

        if let last = before.last, !last.isWhitespace, !"([{“‘\"@#/".contains(last), !text.hasPrefix("\n") {
            text = " " + text
        }
        if let next = after.first, next.isLetter || next.isNumber { text += " " }
        return text
    }

    // MARK: - Helpers

    /// Only words that are never names, so "John" keeps its capital.
    private static let commonWords: Set<String> = [
        "a", "about", "actually", "after", "all", "also", "am", "an", "and", "any", "are", "as", "at", "basically",
        "be", "because", "before", "but", "by", "can", "could", "did", "do", "does", "for", "from", "had",
        "has", "have", "he", "her", "his", "how", "if", "in", "into", "is", "it", "it's", "just", "like", "maybe",
        "my", "no", "not", "of", "on", "or", "our", "please", "probably", "really", "she", "should", "so", "some", "than", "that",
        "that's", "the", "their", "then", "there", "they", "this", "to", "was", "we", "we're", "were", "what", "when",
        "where", "which", "while", "who", "why", "with", "would", "yes", "you", "you're", "your",
    ]

    private static func lowercaseCommonFirstWord(_ text: String) -> String {
        let first = text.prefix { $0.isLetter || $0 == "'" || $0 == "’" }
        guard commonWords.contains(first.lowercased().replacingOccurrences(of: "’", with: "'")) else { return text }
        return first.lowercased() + text.dropFirst(first.count)
    }

    private static func capitalizeSentences(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"(?:[.?!]\s+|\n)([a-z])(?=[a-z']*\b)"#) else { return text }
        let result = NSMutableString(string: text)
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let range = match.range(at: 1)
            result.replaceCharacters(in: range, with: result.substring(with: range).uppercased())
        }
        return result as String
    }

    private static func replace(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }
}
