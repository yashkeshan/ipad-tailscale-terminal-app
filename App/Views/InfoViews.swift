import TotominalKit
import SwiftUI

/// A page to read: one column of a comfortable width. It begins with its own title, so the bar
/// shows the title only once that has scrolled away.
struct ReadingPage<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var scrolled = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) { content }
                .textSelection(.enabled)
                .padding(24)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 110 } action: { _, now in
            scrolled = now
        }
        .themedPage()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: scrolled ? nil : .title)
    }
}

/// Something set apart from the text around it.
struct Card<Content: View>: View {
    @Environment(\.appTheme) private var theme
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(theme.surface), in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Web links in a card, each a row.
private struct LinkCard: View {
    @Environment(\.appTheme) private var theme
    let links: [(title: String, symbol: String, tone: Tone, url: URL)]

    var body: some View {
        Card {
            VStack(spacing: 12) {
                ForEach(Array(links.enumerated()), id: \.element.url) { index, link in
                    if index > 0 { Divider().overlay(Color(theme.separator)) }
                    WebLinkRow(
                        title: link.title, symbol: link.symbol, tone: link.tone, url: link.url,
                        id: "page-link-\(link.url.lastPathComponent)")
                }
            }
        }
    }
}

/// A legal text: what matters first, in a card, then a heading and its paragraphs at a time.
private struct LegalPage: View {
    @Environment(\.appTheme) private var theme
    let title: String
    let symbol: String
    let tone: Tone
    let effective: String
    let summary: (title: String, text: String)
    let sections: [(title: String, text: String)]
    let links: [(title: String, symbol: String, tone: Tone, url: URL)]

    var body: some View {
        ReadingPage {
            VStack(alignment: .leading, spacing: 14) {
                IconTile(symbol: symbol, tone: tone, size: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    Text(effective).font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text(summary.title).font(.headline).accessibilityAddTraits(.isHeader)
                    Text(summary.text).lineSpacing(3)
                }
            }
            ForEach(sections, id: \.title) { section in
                VStack(alignment: .leading, spacing: 12) {
                    Text(section.title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    ForEach(section.text.components(separatedBy: "\n\n"), id: \.self) { paragraph in
                        Text(paragraph).lineSpacing(3)
                    }
                }
                .padding(.top, 8)
            }
            LinkCard(links: links).padding(.top, 4)
        }
        .navigationTitle(title)
    }
}

/// The same text as docs/PRIVACY.md and the website.
struct PrivacyView: View {
    var body: some View {
        LegalPage(
            title: "Privacy Policy", symbol: "lock.fill", tone: .green, effective: "Effective 23 December 2026",
            summary: ("No data collected", "Totominal is an SSH terminal for iPad and iPhone. It has no accounts, analytics, advertising or tracking. The developer, Yash Keshan, collects no data from the app."),
            sections: [
                ("What stays on your device", "Computers, settings, open tabs, trusted server keys, command history and pinned commands are stored in the app's private storage. They are included in your device backups. Nothing is synced between devices, and scrollback isn't saved.\n\nPrivate keys, and passwords you choose to save, are kept in the system Keychain. They can be read only on this device while it is unlocked, and are not synced to iCloud.\n\nCommand history helps the app suggest commands. Lines that look like they contain a password, token or other secret are left out, as are destructive commands. No filter is perfect, so you can clear the history at any time in Settings."),
                ("What leaves your device", "Only the SSH connections you make to the computers you add. To suggest file names, installed commands and Git branches, the app lists them on that computer over the same connection. The results are not sent anywhere else.\n\nIf a computer shows a web link and you tap it, the link opens in your browser.\n\nYour network or VPN provider, and the computers you connect to, have their own policies."),
                ("Apple Intelligence and Siri", "The command assistant uses Apple's model on this device only. It is given your question and, when known, the current folder's name, the kind of system and which well-known tools are installed there, never terminal output, passwords or addresses.\n\nIf Siri and Spotlight is on, the system is told the names of your computers so you can find and ask for them, and Shortcuts can list your pinned commands. Turning it off removes them."),
                ("Removing your data", "Delete computers, keys and pinned commands in the app, and clear history in Settings. If you delete the app, the system may keep its Keychain items. Totominal erases any left over if you install it again."),
                ("If you ask for support", "The support form on the website sends what you type, with your email address, to the developer, who uses it only to help you. The website's privacy page says how long it is kept and how to have it deleted. Issues on GitHub are public."),
                ("Apple", "If you have chosen to share analytics with app developers in your device settings, Apple may give the developer crash reports and usage statistics. Apple's privacy policy covers these."),
                ("Children", "The app is a general-purpose tool and collects no data from anyone, including children."),
                ("Changes and questions", "Changes to this policy are published on the website with a new date. For questions, use the support form there."),
            ],
            links: [
                ("Privacy policy on the web", "globe", .blue, AppInfo.privacy),
                ("Get Support", "envelope.fill", .green, AppInfo.support),
            ])
    }
}

/// The same text as docs/TERMS.md and the website.
struct TermsView: View {
    var body: some View {
        LegalPage(
            title: "Terms of Use", symbol: "doc.text.fill", tone: .yellow, effective: "Effective 23 December 2026",
            summary: ("In short", "By using Totominal you agree to these terms. They are between you and Yash Keshan, the developer."),
            sections: [
                ("Your licence", "If you got Totominal from the App Store, Apple's standard licence for apps applies. These terms add to it, and where they differ, Apple's licence applies.\n\nThe source code is public under the Apache License 2.0, which covers what you may do with the code. The licences of the code and themes built in are under Acknowledgements."),
                ("Your computers", "Connect only to computers that you own or have permission to use, and follow the rules that apply to them. You are responsible for the commands you run and for what they do. Keep backups of anything you can't afford to lose."),
                ("Suggestions can be wrong", "Suggested commands come from your history, built-in lists and, where available, Apple Intelligence. They can be wrong or wrong for your computer. Totominal never presses Return for you: read a command before you run it. A warning about a risky command is a help, not a guarantee, and a missing warning doesn't mean a command is safe."),
                ("Keys and passwords", "Keep your device locked and up to date. Check a computer's fingerprint before you trust it. Private keys stay on the device they were made on and can't be recovered, so keep another way to sign in."),
                ("Connections", "Totominal doesn't provide a network, a VPN or a computer to connect to. Your network, VPN and hosting providers have their own terms. The system can end connections when the app is in the background, so don't rely on Totominal alone where a dropped connection could cause harm."),
                ("No warranty", "Totominal is provided as is, without warranties of any kind, as far as the law allows."),
                ("Liability", "As far as the law allows, the developer is not liable for lost data, lost profits, interruptions or indirect losses from using Totominal, or for more than you paid for it. Nothing here limits rights that can't be limited by law, such as your rights as a consumer, or liability for fraud, or for death or injury caused by negligence."),
                ("Lawful use", "Don't use Totominal to break the law or to get into computers without permission. It contains encryption, so follow the export and sanctions laws that apply to you."),
                ("Names", "Totominal is an independent app, not made by, affiliated with or endorsed by Tailscale Inc. or Apple Inc. Tailscale is a trademark of Tailscale Inc. Apple, iPad, iPhone, Mac and Siri are trademarks of Apple Inc. Other names belong to their owners."),
                ("Changes and questions", "If these terms change, the new version is published on the website with a new date. If part of them can't be enforced, the rest still applies. For questions, use the support form on the website."),
            ],
            links: [
                ("Terms on the web", "globe", .blue, AppInfo.terms),
                ("Apple's standard licence", "doc.text.fill", .yellow, AppInfo.appleLicence),
                ("Get Support", "envelope.fill", .green, AppInfo.support),
            ])
    }
}

struct AboutView: View {
    @Environment(\.appTheme) private var theme

    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 14) {
                    AppMark(size: 96)
                    VStack(spacing: 4) {
                        Text(AppInfo.name).font(.title.bold()).accessibilityAddTraits(.isHeader)
                        Text("Version \(AppInfo.version) (\(build))")
                            .font(.subheadline)
                            .foregroundStyle(Color(theme.secondaryText))
                    }
                    Text("An open source SSH terminal for iPad and iPhone, made by Yash Keshan, an independent developer.")
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }
            Section {
                link("Website", "globe", .blue, AppInfo.website)
                link("Get Support", "envelope.fill", .green, AppInfo.support)
                link("Source Code", "chevron.left.forwardslash.chevron.right", .magenta, AppInfo.source)
            }
            .themedRows()
            Section {
                NavigationLink { PrivacyView() } label: {
                    RowLabel(title: "Privacy Policy", symbol: "lock.fill", tone: .green)
                }
                NavigationLink { TermsView() } label: {
                    RowLabel(title: "Terms of Use", symbol: "doc.text.fill", tone: .yellow)
                }
                NavigationLink { AcknowledgementsView() } label: {
                    RowLabel(title: "Acknowledgements", symbol: "heart.fill", tone: .magenta)
                }
                .accessibilityIdentifier("acknowledgements-link")
            } footer: {
                GroupNote("The source code is public under the Apache License 2.0. Totominal is not made by, affiliated with or endorsed by Tailscale Inc. or Apple Inc. All names belong to their owners.")
            }
            .themedRows()
        }
        .themedPage()
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func link(_ title: String, _ symbol: String, _ tone: Tone, _ url: URL) -> some View {
        WebLinkRow(title: title, symbol: symbol, tone: tone, url: url, id: "page-link-\(url.lastPathComponent)")
    }
}

/// The code and themes built into the app, each with its licence.
struct AcknowledgementsView: View {
    @State private var entries: [Entry] = []

    /// One part of ThirdPartyLicenses.txt. Its first line is a name, with the licence in
    /// brackets, and the second may be the address of the project.
    struct Entry: Identifiable {
        let id: Int
        let title: String
        let licence: String?
        let url: URL?
        let text: String

        init?(id: Int, _ part: String) {
            var lines = part.trimmingCharacters(in: .newlines).components(separatedBy: "\n")
            guard let first = lines.first, !first.isEmpty else { return nil }
            lines.removeFirst()
            self.id = id
            if first.hasSuffix(")"), let open = first.lastIndex(of: "(") {
                title = first[..<open].trimmingCharacters(in: .whitespaces)
                licence = String(first[first.index(after: open)...].dropLast())
            } else {
                title = first
                licence = nil
            }
            url = lines.first.flatMap { $0.hasPrefix("https://") ? URL(string: $0) : nil }
            if url != nil { lines.removeFirst() }
            text = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(entries) { entry in
                    NavigationLink {
                        LicencePage(entry: entry)
                    } label: {
                        RowLabel(title: entry.title, detail: entry.licence)
                    }
                    .accessibilityIdentifier("licence-\(entry.id)")
                }
            } footer: {
                GroupNote("\(AppInfo.name) is built with the work of these people and projects. Thank you.")
            }
            .themedRows()
        }
        .themedPage()
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard let url = Bundle.main.url(forResource: "ThirdPartyLicenses", withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return }
            entries = text.components(separatedBy: "\n" + String(repeating: "=", count: 60) + "\n")
                .enumerated().compactMap { Entry(id: $0.offset, $0.element) }
        }
    }
}

private struct LicencePage: View {
    let entry: AcknowledgementsView.Entry

    var body: some View {
        ReadingPage {
            Text(entry.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let url = entry.url {
                Card {
                    WebLinkRow(
                        title: "Project page", symbol: "globe", url: url, id: "page-link-\(url.lastPathComponent)")
                }
            }
            // In parts, because one very long text is slow to lay out.
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(Array(entry.text.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph).font(.footnote).lineSpacing(2)
                }
            }
        }
        .navigationTitle(entry.licence ?? "Licence")
    }
}
