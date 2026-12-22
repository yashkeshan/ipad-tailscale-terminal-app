import Foundation

/// Quoting and inspection of text headed for a shell.
public enum ShellText {
    /// Control characters and invisible direction overrides.
    public static func isUnsafeScalar(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        if v < 0x20 || (0x7F...0x9F).contains(v) { return true }
        // Line separators, bidirectional controls and zero width characters can disguise text.
        return v == 0x2028 || v == 0x2029 || v == 0x200B || v == 0x200E || v == 0x200F || v == 0xFEFF
            || (0x202A...0x202E).contains(v) || (0x2066...0x2069).contains(v)
    }

    public static func isSafeCandidate(_ text: String) -> Bool {
        !text.isEmpty && !text.unicodeScalars.contains(where: isUnsafeScalar)
    }

    public enum QuoteStyle: Sendable, Equatable {
        case none, single, double
    }

    /// Escapes text so it can follow what the user already typed. Returns nil if it can't be
    /// done safely in that quoting context.
    public static func escape(_ text: String, in style: QuoteStyle, atWordStart: Bool) -> String? {
        guard !text.unicodeScalars.contains(where: isUnsafeScalar) else { return nil }
        switch style {
        case .none:
            var out = ""
            for (index, character) in text.enumerated() {
                if isPlain(character) || (character == "~" && !(atWordStart && index == 0))
                    || (character == "#" && !(atWordStart && index == 0)) {
                    out.append(character)
                } else {
                    out.append("\\")
                    out.append(character)
                }
            }
            return out
        case .single:
            return text.replacingOccurrences(of: "'", with: "'\\''")
        case .double:
            // History expansion applies inside double quotes and can't be escaped portably.
            if text.contains("!") { return nil }
            var out = ""
            for character in text {
                if "\"$`\\".contains(character) { out.append("\\") }
                out.append(character)
            }
            return out
        }
    }

    private static func isPlain(_ character: Character) -> Bool {
        if !character.isASCII { return !character.isWhitespace }
        return character.isLetter || character.isNumber || "_@%+=:,./-".contains(character)
    }

    /// A paste that would run something, or that hides control characters, needs a question first.
    public static func pasteNeedsConfirmation(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0 != "\t" && isUnsafeScalar($0) && $0.value != 0xFEFF }
    }
}
