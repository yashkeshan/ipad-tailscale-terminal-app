import Foundation

/// A request and the command that is right for it.
public struct AssistantExample: Decodable, Equatable, Sendable {
    public var request: String
    public var command: String
    /// Other words people use for it.
    var keywords: String
    /// Only for this kind of system, or nil for any.
    var system: String?
    /// Only on a computer that has this tool, or nil for any.
    var tool: String?

    private enum CodingKeys: String, CodingKey {
        case request = "q", keywords = "k", command = "c", system = "s", tool = "t"
    }
}

/// Requests with commands known to be right, for the on-device model to go by. A small model
/// copies what it is shown, so it only sees the few that are close to what was asked.
public enum AssistantExamples {
    static let all: [AssistantExample] = {
        guard let url = Bundle.module.url(forResource: "examples", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let examples = try? JSONDecoder().decode([AssistantExample].self, from: data) else { return [] }
        return examples
    }()

    /// The closest examples, the best last, where the model heeds them most. Empty when nothing
    /// is like the question.
    public static func nearest(
        to question: String, system: String?, tools: [String], limit: Int = 5
    ) -> [AssistantExample] {
        let asked = Set(words(question))
        let mayDestroy = AssistantFilter.asksToDestroy(question)
        let fitting = indexed.filter { item in
            (mayDestroy || !item.isDestructive)
                && (item.example.system == nil || item.example.system == (system ?? "Linux"))
                && item.example.tool.map(tools.contains) != false
        }
        let scored = fitting.map { item -> (example: AssistantExample, score: Double) in
            // Its own words say more than the other words for it, and rare words more than common ones.
            let score = asked.reduce(0.0) { sum, word in
                let part = item.request.contains(word) ? 1.5 : item.keywords.contains(word) ? 1 : 0
                return sum + part * rarity[word, default: 0]
            }
            // Of two that share the same words, the one with less beside them is closer.
            return (item.example, score / (4 + Double(item.request.subtracting(asked).count)))
        }
        guard let best = scored.map(\.score).max(), best > 0 else { return [] }
        // The very same request needs no others, which would only lead away from it.
        if let same = fitting.first(where: { $0.request == asked }) { return [same.example] }
        return scored.enumerated()
            .filter { $0.element.score >= best * 0.5 }
            .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            .prefix(limit).reversed().map(\.element.example)
    }

    private struct Item {
        var example: AssistantExample
        var request: Set<String>
        var keywords: Set<String>
        var isDestructive: Bool
    }

    private static let indexed = all.map {
        Item(
            example: $0, request: Set(words($0.request)), keywords: Set(words($0.keywords)),
            isDestructive: AssistantFilter.isDestructive($0.command))
    }

    private static let rarity: [String: Double] = {
        var counts: [String: Int] = [:]
        for item in indexed { for word in item.request.union(item.keywords) { counts[word, default: 0] += 1 } }
        return counts.mapValues { log(Double(indexed.count + 1) / Double($0)) }
    }()

    private static let fillers: Set<String> = [
        "a", "an", "the", "of", "in", "on", "to", "for", "from", "and", "or", "with", "by", "at", "as", "it", "its", "is",
        "are", "be", "been", "has", "do", "doe", "did", "im", "i", "me", "my", "you", "this", "that", "here", "can", "please", "but",
        "s", "what", "which", "how", "have", "am", "there", "want", "need", "some", "one", "show", "see", "find", "list", "tell", "give", "get",
    ]

    /// Lowercase words without their usual endings, so that "folders" is "folder".
    static func words(_ text: String) -> [String] {
        let parts = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return parts.filter { !fillers.contains($0) }.map(stem)
    }

    private static func stem(_ word: String) -> String {
        var stem = word
        for ending in ["ies", "ing", "ed", "es", "s"] where word.hasSuffix(ending) && word.count > ending.count + 1 {
            stem = String(word.dropLast(ending.count))
            if ending == "ies" { stem += "y" }
            // "running" is "run".
            if ending == "ing" || ending == "ed", stem.count > 3, let last = stem.last, "nptg".contains(last),
               stem.dropLast().last == last {
                stem.removeLast()
            }
            break
        }
        // "use" and "using", "file" and "files" end up the same.
        if stem.count > 2, stem.hasSuffix("e") { stem.removeLast() }
        return stem
    }
}
