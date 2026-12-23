import Testing
@testable import TotominalKit

@Suite struct ShortcutTests {
    private var every: [KeyCombination] {
        Shortcuts.all.flatMap { ($0.keys.map { [$0] } ?? []) + $0.alternates }
    }

    @Test func everyCommandIsListedOnceWithATitle() {
        #expect(Shortcuts.all.map(\.command).count == ShortcutCommand.allCases.count)
        #expect(Set(Shortcuts.all.map(\.command)) == Set(ShortcutCommand.allCases))
        #expect(Shortcuts.all.allSatisfy { !$0.title.isEmpty })
        for menu in ShortcutMenu.allCases { #expect(!Shortcuts.inMenu(menu).isEmpty, "\(menu)") }
    }

    @Test func noCombinationIsUsedTwice() {
        #expect(Set(every).count == every.count)
    }

    @Test func theSystemsCombinationsAreLeftAlone() {
        let system: [KeyCombination] = [
            KeyCombination("h"), KeyCombination(" "), KeyCombination(.tab), KeyCombination("q"),
            KeyCombination("d", [.option, .command]), KeyCombination("3", [.shift, .command]),
            KeyCombination("4", [.shift, .command]), KeyCombination("5", [.shift, .command]),
            KeyCombination("f", [.control, .command]), KeyCombination(" ", [.control, .command]),
        ]
        for keys in system { #expect(!every.contains(keys), "\(keys.symbols)") }
    }

    /// Control belongs to the shell, and so do plain and Option keys.
    @Test func everyShortcutUsesCommandExceptControlTab() {
        let exceptions: Set<KeyCombination> = [KeyCombination(.tab, .control), KeyCombination(.tab, [.control, .shift])]
        for keys in every where !keys.modifiers.contains(.command) {
            #expect(exceptions.contains(keys), "\(keys.symbols)")
        }
    }

    @Test func listedKeysAreOnesTheSystemLeavesToApps() {
        #expect(Shortcuts.of(.help).keys?.symbols == "⌥⌘/")
        #expect(Shortcuts.of(.settings).keys?.symbols == "⌥⌘,")
        #expect(!Shortcuts.of(.settings).listsAlternates, "⌘, is iPadOS's own")
        #expect(!every.contains(KeyCombination("?")))
    }

    @Test func onlyControlTabIsTakenFromTheShell() {
        #expect(Shortcuts.withoutCommand(.tab, .control) == .nextTab)
        #expect(Shortcuts.withoutCommand(.tab, [.control, .shift]) == .previousTab)
        #expect(Shortcuts.withoutCommand(.tab, []) == nil)
        #expect(Shortcuts.withoutCommand(.tab, .shift) == nil)
        #expect(Shortcuts.withoutCommand(.character("t"), .command) == nil)
        let others: [KeyCombination.Key] = "abcdefghijklmnopqrstuvwxyz0123456789[]\\/-=,.;'` "
            .map { .character($0) } + [.left, .right, .up, .down, .delete]
        for key in others {
            for modifiers: KeyCombination.Modifiers in [[], .shift, .control, .option, [.control, .shift]] {
                #expect(Shortcuts.withoutCommand(key, modifiers) == nil, "\(key) \(modifiers)")
            }
        }
    }

    @Test func symbolsFollowApplesOrder() {
        #expect(KeyCombination("s", [.command, .control]).symbols == "⌃⌘S")
        #expect(KeyCombination(.up, [.command, .shift]).symbols == "⇧⌘↑")
        #expect(KeyCombination("w", [.command, .option]).symbols == "⌥⌘W")
        #expect(ShortcutCommand.lastTab.tabNumber == 9)
        #expect(ShortcutCommand.tab3.tabNumber == 3)
    }

    @Test func focusMovesByDirection() {
        var space = Workspace()
        let left = space.newTab(.practice)
        let topRight = space.split(.horizontal)!
        let bottomRight = space.split(.vertical)!
        #expect(space.focusedPane == bottomRight)
        space.moveFocus(.right)
        #expect(space.focusedPane == bottomRight, "nothing further right")
        space.moveFocus(.up)
        #expect(space.focusedPane == topRight)
        space.moveFocus(.left)
        #expect(space.focusedPane == left)
        space.moveFocus(.up)
        #expect(space.focusedPane == left)
        space.moveFocus(.right)
        #expect(space.focusedPane == topRight, "the first of two equal neighbours")
        space.moveFocus(.down)
        #expect(space.focusedPane == bottomRight)
    }
}
