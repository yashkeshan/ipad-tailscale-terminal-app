import TotominalKit
import SwiftUI

/// What a pane says about its connection. It covers only the bottom, so the scrollback
/// stays readable.
struct ConnectionOverlay: View {
    @Environment(AppModel.self) private var model
    let window: WindowState
    let pane: Pane
    let session: PaneSession
    let theme: AppTheme
    @State private var password = ""
    @State private var savesPassword = false
    @State private var confirmingReplace = false

    var body: some View {
        if session.needsPassword {
            card { passwordPrompt }
        } else {
            switch session.controller.state {
            case .connected:
                EmptyView()
            case .idle:
                card {
                    heading("Not connected", "")
                    buttons("Connect")
                }
            case .connecting:
                card { progress("Connecting…") }
            case .verifyingHost:
                if let prompt = session.controller.hostKeyPrompt {
                    card { hostKeyQuestion(prompt) }
                }
            case .authenticating:
                card {
                    progress("Signing in…")
                    banner
                    Button("Cancel") { session.controller.disconnect() }
                        .buttonStyle(.bordered)
                }
            case .disconnected(let reason):
                card { ended(reason) }
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let inner = content()
        return ViewThatFits(in: .vertical) {
            cardBody(inner)
            ScrollView { cardBody(inner) }
        }
        .environment(\.appTheme, theme)
        .tint(Color(theme.accent))
        .frame(maxWidth: 520)
        .foregroundStyle(Color(theme.text))
        .background(Color(theme.surface), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(theme.separator)))
        .padding(12)
    }

    private func cardBody<Content: View>(_ content: Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func heading(_ title: String, _ detail: String) -> some View {
        Text(title).font(.headline).accessibilityIdentifier("connection-title")
        if !detail.isEmpty {
            Text(detail).font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                .accessibilityIdentifier("connection-detail")
        }
    }

    private func progress(_ title: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(title).font(.headline)
        }
    }

    @ViewBuilder private var banner: some View {
        if !session.controller.bannerText.isEmpty {
            Text(session.controller.bannerText)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .accessibilityIdentifier("banner")
            ForEach(session.controller.bannerLinks, id: \.self) { url in
                Link("Open \(url.absoluteString)", destination: url)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("banner-link")
            }
        }
    }

    private var passwordPrompt: some View {
        Group {
            heading("Password for \(session.title)", "")
            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
                .textContentType(.password)
                .submitLabel(.go)
                .onSubmit(submit)
                .accessibilityIdentifier("password-field")
            Toggle("Save password on this device", isOn: $savesPassword)
                .accessibilityIdentifier("save-password")
                .onAppear {
                    // Already chosen in the host's settings, or off.
                    if case .host(let id) = pane.target { savesPassword = model.host(id)?.savePassword == true }
                }
            HStack {
                Button(action: submit) { ProminentLabel("Connect") }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("password-connect")
                closeButton
            }
        }
    }

    private func submit() {
        guard !password.isEmpty else { return }
        session.connect(password: password, save: savesPassword)
        password = ""
    }

    @ViewBuilder private func hostKeyQuestion(_ prompt: HostKeyPrompt) -> some View {
        heading("First connection to \(prompt.host)", "Check that this fingerprint matches the server's before you trust it.")
        Text("\(prompt.keyType)\n\(prompt.fingerprint)")
            .font(.footnote.monospaced())
            .textSelection(.enabled)
            .accessibilityIdentifier("host-fingerprint")
        HStack {
            Button {
                session.controller.answerHostKey(true)
            } label: {
                ProminentLabel("Trust and Connect")
            }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("trust-host")
            Button("Cancel") { session.controller.answerHostKey(false) }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("reject-host")
        }
    }

    @ViewBuilder private func ended(_ reason: DisconnectReason) -> some View {
        heading(reason.title, reason.nextStep)
        banner
        if case .hostKeyChanged(let old, let new) = reason {
            Text("Saved:  \(old)\nOffered: \(new)")
                .font(.footnote.monospaced())
                .foregroundStyle(Color(theme.danger))
                .textSelection(.enabled)
                .accessibilityIdentifier("changed-fingerprints")
            Button("Replace Saved Key…", role: .destructive) { confirmingReplace = true }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("replace-key")
                .confirmationDialog("Replace the saved key?", isPresented: $confirmingReplace, titleVisibility: .visible) {
                    Button("Replace Key", role: .destructive, action: replaceKey)
                } message: {
                    Text("Only do this if you know why the server's key changed. You'll be shown the new fingerprint.")
                }
        }
        buttons(retryTitle(reason))
    }

    /// A shell that ended is reconnected; anything that failed is tried again.
    private func retryTitle(_ reason: DisconnectReason) -> String {
        !reason.isFailure || reason == .connectionLost ? "Reconnect" : "Try Again"
    }

    /// Plain, so that each card has one main button.
    private var closeButton: some View {
        Button {
            window.close(pane: pane.id)
        } label: {
            Text("Close").foregroundStyle(Color(theme.accent)).frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
    }

    private func buttons(_ title: String) -> some View {
        HStack {
            Button {
                session.connect()
            } label: {
                ProminentLabel(title)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("reconnect")
            closeButton
                .accessibilityIdentifier("close-pane-card")
        }
    }

    private func replaceKey() {
        guard case .host(let id) = pane.target, let host = model.host(id) else { return }
        model.knownHosts.forget(host: host.hostname, port: host.port)
        session.connect()
    }
}
