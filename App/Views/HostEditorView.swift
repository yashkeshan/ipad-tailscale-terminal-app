import TotominalKit
import SwiftUI

struct HostEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    private let original: HostProfile
    @State private var host: HostProfile
    @State private var port: String
    @State private var password = ""
    @State private var method: Method
    @State private var keyID: UUID?
    @State private var usesTmux: Bool
    @State private var tmuxName: String
    @State private var saveProblem: String?
    @FocusState private var focus: String?

    private enum Method: Hashable {
        case password, key, none
    }

    init(host: HostProfile) {
        original = host
        _host = State(initialValue: host)
        _port = State(initialValue: HostProfile.portText(host.port))
        switch host.auth {
        case .password: _method = State(initialValue: .password)
        case .none: _method = State(initialValue: .none)
        case .key(let id):
            _method = State(initialValue: .key)
            _keyID = State(initialValue: id)
        }
        _usesTmux = State(initialValue: host.tmuxSession != nil)
        _tmuxName = State(initialValue: host.tmuxSession ?? "")
    }

    private var result: HostProfile {
        var value = host
        value.hostname = HostProfile.normalizedHostname(host.hostname)
        value.username = host.username.trimmingCharacters(in: .whitespaces)
        value.port = HostProfile.port(from: port)
        switch method {
        case .password: value.auth = .password
        case .none: value.auth = .none
        case .key: value.auth = keyID.map(AuthKind.key) ?? .password
        }
        value.tmuxSession = usesTmux ? HostProfile.sanitizedTmuxName(tmuxName.isEmpty ? "main" : tmuxName) : nil
        return value
    }

    private var problem: String? {
        if method == .key && !model.keys.keys.contains(where: { $0.id == keyID }) { return "Choose or create a key." }
        return result.validationError
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    field("Name", prompt: "Optional", text: $host.name, id: "host-name", next: "host-address")
                    field("Address", prompt: "studio.local", text: $host.hostname, id: "host-address", next: "host-port")
                        .keyboardType(.URL)
                    field("Port", prompt: "22", text: $port, id: "host-port", next: "host-user")
                        .keyboardType(.numbersAndPunctuation)
                    field("User name", prompt: "Your account there", text: $host.username, id: "host-user", next: method == .password ? "host-password" : nil)
                        .textContentType(.username)
                } header: {
                    GroupTitle("Computer")
                } footer: {
                    // Here rather than at the end, which the keyboard covers.
                    if let problem, !host.hostname.isEmpty {
                        Text(problem).foregroundStyle(Color(theme.danger)).accessibilityIdentifier("host-problem")
                    }
                }
                .themedRows()
                Section {
                    Picker("Sign in with", selection: $method) {
                        Text("Password").tag(Method.password)
                        Text("Key").tag(Method.key)
                        Text("Tailscale SSH").tag(Method.none)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("sign-in-method")
                    switch method {
                    case .password:
                        SecureField(model.savedPassword(host.id) == nil ? "Password" : "Saved password (unchanged)", text: $password)
                            .focused($focus, equals: "host-password")
                            .accessibilityIdentifier("host-password")
                        Toggle("Save password on this device", isOn: $host.savePassword)
                    case .key:
                        Picker("Key", selection: $keyID) {
                            Text("None").tag(UUID?.none)
                            ForEach(model.keys.keys) { key in
                                Text(key.name).tag(UUID?.some(key.id))
                            }
                        }
                        .accessibilityIdentifier("host-key-picker")
                        .themedMenu()
                        NavigationLink {
                            KeyListView()
                        } label: {
                            RowLabel(title: model.keys.keys.isEmpty ? "Create a key" : "Manage keys", symbol: "key.fill", tone: .yellow)
                        }
                        .accessibilityIdentifier("manage-keys")
                    case .none:
                        EmptyView()
                    }
                } header: {
                    GroupTitle("How you sign in")
                } footer: {
                    GroupNote(signInNote)
                }
                .themedRows()
                Section {
                    ToggleRow(
                        title: "Resume with tmux", detail: "Work goes on there if this device sleeps or the connection drops.",
                        isOn: $usesTmux, id: "tmux-toggle")
                    if usesTmux {
                        field("Session name", prompt: "main", text: $tmuxName, id: "tmux-name")
                    }
                } header: {
                    GroupTitle("Keep work running")
                } footer: {
                    GroupNote("tmux must be installed on the computer. Suggestions pause inside it.")
                }
                .themedRows()
                Section {
                    Picker("Theme for this computer", selection: $host.themeID) {
                        Text("Same as app").tag(String?.none)
                        ForEach(Themes.all) { theme in
                            Text(theme.name).tag(String?.some(theme.id))
                        }
                    }
                    .accessibilityIdentifier("host-theme")
                    .themedMenu()
                } header: {
                    GroupTitle("Look")
                } footer: {
                    GroupNote("A theme of its own makes it easy to see which computer you are typing on.")
                }
                .themedRows()
            }
            .themedPage()
            // A swipe must not throw away what was typed. Cancel still does.
            .interactiveDismissDisabled(result != original || !password.isEmpty)
            .alert("Not saved", isPresented: Binding(get: { saveProblem != nil }, set: { if !$0 { saveProblem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveProblem ?? "")
            }
            .navigationTitle(model.host(host.id) == nil ? "New Computer" : "Edit Computer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let failure = model.save(result, password: password) {
                            saveProblem = failure
                        } else {
                            dismiss()
                        }
                    }
                    .disabled(problem != nil)
                    .accessibilityIdentifier("save-host")
                }
            }
        }
    }

    private var signInNote: String {
        switch method {
        case .password: "Saved in this device's Keychain, or asked for each time you connect."
        case .key: "Safer than a password. Its private half never leaves this device."
        case .none: "No password or key is sent. Use this when the computer has Tailscale SSH turned on; it may ask you to approve the sign-in in a browser."
        }
    }

    /// The label stays in view once something is typed. Return goes on to the `next` field,
    /// which the keyboard may cover.
    private func field(
        _ label: String, prompt: String, text: Binding<String>, id: String, next: String? = nil
    ) -> some View {
        LabeledContent(label) {
            TextField(label, text: text, prompt: Text(prompt).foregroundStyle(Color(theme.secondaryText).opacity(0.8)))
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: id)
                .submitLabel(next == nil ? .done : .next)
                .onSubmit { focus = next }
                .accessibilityIdentifier(id)
        }
    }
}
