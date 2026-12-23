import Foundation
import Testing
@testable import TotominalKit

@Suite struct ModelTests {
    @Test func validatesHosts() {
        #expect(HostProfile(name: "", hostname: "spark", username: "me").validationError == nil)
        #expect(HostProfile(name: "", hostname: "[fd7a:115c::1]", username: "me").validationError == nil)
        #expect(HostProfile(name: "", hostname: "", username: "me").validationError != nil)
        #expect(HostProfile(name: "", hostname: "a b", username: "me").validationError != nil)
        #expect(HostProfile(name: "", hostname: "me@spark", username: "me").validationError != nil)
        #expect(HostProfile(name: "", hostname: "spark", port: 70000, username: "me").validationError != nil)
        #expect(HostProfile(name: "", hostname: "spark", username: " ").validationError != nil)
        #expect(HostProfile.normalizedHostname(" [::1] ") == "::1")
        #expect(HostProfile(name: "", hostname: "::1", port: 2222, username: "me").address == "me@[::1]:2222")
    }

    @Test func tmuxNameCannotInject() {
        #expect(HostProfile.sanitizedTmuxName("work'; id; '") == "workid")
        #expect(HostProfile.sanitizedTmuxName("$(x)") == "x")
        #expect(HostProfile.sanitizedTmuxName("--help") == "totominal")
        #expect(HostProfile.sanitizedTmuxName("") == "totominal")
        #expect(HostProfile.tmuxCommand(session: "a b").contains("new-session -A -s ab;"))
    }

    @Test func settingsDecodeFromAnOlderFile() throws {
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"fontSize": 20}"#.utf8))
        #expect(decoded.fontSize == 20)
        #expect(decoded.themeID == "totominal-dusk")
        #expect(decoded.activeThemeID(systemIsDark: false) == "totominal-dawn")
    }

    @Test func themesAreCompleteAndReadable() {
        #expect(Themes.all.count >= 20)
        #expect(Set(Themes.all.map(\.id)).count == Themes.all.count)
        #expect(Themes.all.contains { $0.id == "totominal-dusk" && $0.isDark })
        #expect(Themes.all.contains { $0.id == "totominal-dawn" && !$0.isDark })
        for theme in Themes.all {
            #expect(theme.ansi.count == 16)
            #expect(theme.text.contrast(with: theme.surface) >= 7, "\(theme.name) text")
            for (role, colour) in [("secondary", theme.secondaryText), ("accent", theme.accent),
                                   ("warning", theme.warning), ("danger", theme.danger), ("success", theme.success)] {
                #expect(colour.contrast(with: theme.surface) >= 4.5, "\(theme.name) \(role)")
            }
            #expect(theme.ghost.contrast(with: theme.background) >= 3, "\(theme.name) ghost")
        }
    }

    @Test func ourThemesUseTheDesignedColours() throws {
        struct Palette: Decodable {
            var bg, fg, acc, sel, sep: String
            var ansi: [String]
        }
        struct Document: Decodable { var themes: [String: Palette] }
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let data = try Data(contentsOf: root.appendingPathComponent("docs/design/palettes.json"))
        let palettes = try JSONDecoder().decode(Document.self, from: data).themes
        let order = ["dawn", "linen", "dusk", "moss", "ember"]
        #expect(Themes.all.prefix(6).map(\.id) == (order + ["violet"]).map { "totominal-\($0)" })
        for key in order {
            let p = try #require(palettes[key])
            let theme = Themes.theme(id: "totominal-\(key)")
            #expect(theme.ansi == p.ansi.compactMap(RGB.init(hex:)), "\(key)")
            #expect(theme.background == RGB(hex: p.bg) && theme.cursorText == RGB(hex: p.bg), "\(key)")
            #expect(theme.foreground == RGB(hex: p.fg) && theme.selectionForeground == RGB(hex: p.fg), "\(key)")
            #expect(theme.accentOverride == RGB(hex: p.acc) && theme.cursor == RGB(hex: p.acc), "\(key)")
            // Linen's is a shade darker as text, to stay readable on its surface.
            if key != "linen" { #expect(theme.accent == RGB(hex: p.acc), "\(key)") }
            #expect(theme.separator == RGB(hex: p.sep), "\(key)")
            #expect(theme.selectionBackground == RGB(hex: p.sel), "\(key)")
        }
        #expect(Themes.theme(id: "totominal-violet").background == RGB(hex: "#140c2b"))
        #expect(Themes.theme(id: "gone").id == "totominal-dusk")
    }

    @Test func badgesAreStableAndReadableInEveryTheme() throws {
        let ids = (0..<40).compactMap { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", $0)) }
        // Written out, so a change of the hash, which would recolour every computer, shows.
        #expect(AppTheme.stableHash(ids[0]) == 0x88201fb960ff6465)
        for theme in Themes.all {
            var fills: Set<RGB> = []
            for target in ids.map(PaneTarget.host) + [.practice] {
                let badge = theme.badge(for: target)
                #expect(badge.fill.contrast(with: badge.ink) >= 4.5, "\(theme.name)")
                #expect(badge.fill == theme.badge(for: target).fill)
                if target != .practice { fills.insert(badge.fill) }
            }
            #expect(fills.count > 1, "\(theme.name) tells computers apart")
        }
    }

    @Test func anEmptyPortFieldMeans22() {
        #expect(HostProfile.portText(22) == "" && HostProfile.portText(2222) == "2222")
        #expect(HostProfile.port(from: "") == 22 && HostProfile.port(from: " 2222 ") == 2222)
        #expect(HostProfile.port(from: "ssh") == 0)
    }

    @Test func computersGetDifferentBadgeColoursAndKeepThem() {
        func host(_ name: String, _ badge: Int? = nil) -> HostProfile {
            HostProfile(name: name, hostname: name, username: "me", badge: badge)
        }
        let first = HostProfile.withBadges(["a", "b", "c", "d", "e"].map { host($0) })
        #expect(Set(first.map(\.badge)).count == 5)
        #expect(HostProfile.withBadges(first) == first)
        // The gap left by a deleted computer is used first, wherever the new one sorts.
        var fewer = first
        let freed = fewer.remove(at: 2).badge
        #expect(HostProfile.withBadges([host("0")] + fewer).first?.badge == freed)
        // A sixth shares, and one from a newer version with more colours gets a known one.
        #expect(HostProfile.withBadges(first + [host("f")]).last?.badge == 0)
        #expect(HostProfile.withBadges([host("g", 99)]).first?.badge == 0)
        for theme in Themes.all {
            #expect(Set(first.map { theme.badge(for: .host($0.id), colour: $0.badge).fill }).count > 1, "\(theme.name)")
        }
    }

    @Test func separatorsCanBeSeenInEveryTheme() {
        for theme in Themes.all {
            #expect(theme.separator.contrast(with: theme.background) >= 1.5, "\(theme.name) on background")
            #expect(theme.separator.contrast(with: theme.surface) >= 1.4, "\(theme.name) on surface")
            // A line, not a second text colour.
            #expect(theme.separator.contrast(with: theme.background) < 3, "\(theme.name) too strong")
        }
    }

    @Test func buttonAndSurfaceTextMeetContrastInEveryTheme() {
        #expect(Themes.all.count == 32)
        for theme in Themes.all {
            #expect(theme.onAccent.contrast(with: theme.accent) >= 4.5, "\(theme.name) button text")
            #expect(theme.text.contrast(with: theme.surface) >= 4.5, "\(theme.name) text on surface")
        }
    }

    @Test func probesRenderOnlyFixedQuotedCommands() {
        #expect(ReadOnlyProbe.listDirectory("/a b/").command == "ls -1Ap -- '/a b/' 2>/dev/null | head -n 1000")
        #expect(ReadOnlyProbe.listDirectory("~/x'$(id)").command == "ls -1Ap -- \"$HOME\"/'x'\\''$(id)' 2>/dev/null | head -n 1000")
        #expect(ReadOnlyProbe.listDirectory("-rf").command?.contains("'./-rf'") == true)
        #expect(ReadOnlyProbe.listDirectory("a\nb").command == nil)
        #expect(ReadOnlyProbe.gitBranches(directory: "~").command?.hasPrefix("git -C \"$HOME\" for-each-ref") == true)
    }

    @Test func truncatedProbeDropsThePartialLine() {
        #expect(ProbeResult(bytes: Array("a\nbc".utf8), truncated: true).lines == ["a"])
        #expect(ProbeResult(bytes: Array("a\nbc".utf8), truncated: false).lines == ["a", "bc"])
    }

    @Test func workingDirectoryFromReports() {
        var cwd = CwdTracker()
        cwd.report(title: "vim notes")
        #expect(cwd.directory == nil)
        cwd.report(title: "me@box: ~/src")
        #expect(cwd.directory == "~/src")
        cwd.report(url: "file://box/home/me/a%20b")
        #expect(cwd.directory == "/home/me/a b")
        cwd.report(title: "me@box: ~")
        #expect(cwd.directory == "/home/me/a b", "OSC 7 wins over titles")
    }

    @Test func findsOnlyWebLinksInBanners() {
        let links = BannerLinks.find(in: "To authenticate, visit: https://login.tailscale.com/a/abc123.\r\nfile:///etc/passwd javascript:x (http://x.test/y)")
        #expect(links.map(\.absoluteString) == ["https://login.tailscale.com/a/abc123", "http://x.test/y"])
        #expect(BannerLinks.displayText("a\u{1b}[31mb\r\n") == "a[31mb")
    }

    @Test func keyRowBytes() {
        #expect(SpecialKey.up.bytes(applicationCursor: false) == [0x1B, 0x5B, 0x41])
        #expect(SpecialKey.up.bytes(applicationCursor: true) == [0x1B, 0x4F, 0x41])
        #expect(SpecialKey.escape.bytes(applicationCursor: false) == [0x1B])
    }

    @Test func eventQueuePausesAndResumesTheProducer() async {
        let queue = TransportEventQueue()
        let changes = Box()
        queue.onFlowChange { changes.append($0) }
        var iterator = queue.makeStream().makeAsyncIterator()
        let chunk = [UInt8](repeating: 0, count: 512 * 1024)
        for _ in 0..<3 { queue.push(.output(chunk)) }
        #expect(changes.values == [true])
        for _ in 0..<3 { _ = await iterator.next() }
        #expect(changes.values == [true, false])
        queue.finish()
        #expect(await iterator.next() == nil)
    }
}

final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Bool] = []
    func append(_ value: Bool) { lock.withLock { stored.append(value) } }
    var values: [Bool] { lock.withLock { stored } }
}

@Suite struct WorkspaceTests {
    @Test func tabsAndSplits() throws {
        var space = Workspace()
        let first = space.newTab(.practice)
        let second = space.split(.horizontal)!
        #expect(second.target == .practice)
        #expect(space.focusedPane == second)
        let third = space.split(.vertical)!
        #expect(space.selected?.root.panes.map(\.id) == [first.id, second.id, third.id])
        space.cyclePane(by: 1)
        #expect(space.focusedPane == first)
        space.cyclePane(by: -1)
        #expect(space.focusedPane == third)
        space.closeFocusedPane()
        #expect(space.focusedPane == second)
        let host = UUID()
        space.newTab(.host(host))
        #expect(space.tabs.count == 2)
        space.selectTab(number: 1)
        #expect(space.focusedPane == second)
        space.selectTab(number: 9)
        #expect(space.focusedPane?.target == .host(host))
        space.cycleTab(by: 1)
        #expect(space.selectedTab == space.tabs[0].id)
        let restored = try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(space))
        #expect(restored == space)
        space.moveTab(space.tabs[1].id, to: 0)
        #expect(space.tabs[0].focused?.target == .host(host))
        space.removeHosts(notIn: [])
        #expect(space.tabs.count == 1)
        space.closePane(first.id)
        space.closePane(second.id)
        #expect(space.tabs.isEmpty && space.selectedTab == nil)
    }

    @Test func layoutTilesTheAreaWithoutOverlap() {
        var space = Workspace()
        let first = space.newTab(.practice)
        let second = space.split(.horizontal)!
        let third = space.split(.vertical)!
        let layout = space.selected!.root.layout(in: PaneRect(x: 0, y: 0, width: 1010, height: 610), gap: 10)
        #expect(layout.panes[first.id] == PaneRect(x: 0, y: 0, width: 500, height: 610))
        #expect(layout.panes[second.id] == PaneRect(x: 510, y: 0, width: 500, height: 300))
        #expect(layout.panes[third.id] == PaneRect(x: 510, y: 310, width: 500, height: 300))
        #expect(layout.dividers.count == 2)
        space.setRatio(0.01, split: layout.dividers[0].id)
        let narrow = space.selected!.root.layout(in: PaneRect(x: 0, y: 0, width: 1010, height: 610), gap: 10)
        #expect(narrow.panes[first.id]?.width == 150, "a pane can't be dragged out of sight")
    }

    @Test func paneCountIsBounded() {
        var space = Workspace()
        space.newTab(.practice)
        for _ in 0..<20 { space.split(.horizontal) }
        #expect(space.allPanes.count == Workspace.maximumPanesPerTab)
    }
}
