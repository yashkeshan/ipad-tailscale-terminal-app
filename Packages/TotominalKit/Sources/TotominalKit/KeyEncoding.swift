/// Bytes for the on-screen key row.
public enum SpecialKey: String, CaseIterable, Sendable {
    case escape, tab, up, down, left, right, home, end, pageUp, pageDown

    public func bytes(applicationCursor: Bool) -> [UInt8] {
        let prefix: [UInt8] = applicationCursor ? [0x1B, 0x4F] : [0x1B, 0x5B]
        switch self {
        case .escape: return [0x1B]
        case .tab: return [0x09]
        case .up: return prefix + [0x41]
        case .down: return prefix + [0x42]
        case .right: return prefix + [0x43]
        case .left: return prefix + [0x44]
        case .home: return prefix + [0x48]
        case .end: return prefix + [0x46]
        case .pageUp: return Array("\u{1b}[5~".utf8)
        case .pageDown: return Array("\u{1b}[6~".utf8)
        }
    }
}
