import TotominalKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct KeysSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack { KeyListView() }
            .environment(\.closeSheet, CloseSheet(id: "keys-done") { dismiss() })
    }
}

struct KeyListView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var problem = ""
    @State private var importing = false
    @FocusState private var naming: Bool

    var body: some View {
        Form {
            if model.keys.keys.isEmpty {
                Section {
                    EmptyPage(
                        title: "Sign in without a password", symbol: "key",
                        detail: "A key has two halves. The private one never leaves this device. The public one goes on your computer, which then lets this device in.")
                        .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(model.keys.keys) { key in
                        NavigationLink {
                            KeyDetailView(key: key)
                        } label: {
                            RowLabel(
                                title: key.name, symbol: key.inSecureEnclave ? "cpu.fill" : "key.fill",
                                tone: key.inSecureEnclave ? .cyan : .yellow,
                                detail: key.inSecureEnclave ? "Secure Enclave · \(key.type.rawValue)" : key.type.rawValue)
                        }
                        .accessibilityIdentifier("key-row-\(key.name)")
                    }
                } header: {
                    GroupTitle("On this device")
                }
                .themedRows()
            }
            Section {
                TextField(
                    "Key name", text: $name,
                    prompt: Text("Name, such as \(UIDevice.current.model)").foregroundStyle(Color(theme.secondaryText)))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($naming)
                    .submitLabel(.done)
                    .accessibilityIdentifier("key-name")
                choice(
                    "Create a key", "Works with almost every computer (Ed25519)", "key.fill", .yellow, id: "generate-key"
                ) {
                    perform { _ = try model.keys.generate(name: name) }
                }
                if model.keys.enclaveAvailable {
                    choice(
                        "Create in the Secure Enclave", "Kept in this device's security chip, so it can never be copied (P-256)",
                        "cpu.fill", .cyan, id: "generate-enclave-key"
                    ) {
                        perform { _ = try model.keys.generateInSecureEnclave(name: name) }
                    }
                }
            } header: {
                GroupTitle("New key")
            }
            .themedRows()
            Section {
                choice(
                    "Import a key…", "Paste one you already use, or choose its file", "square.and.arrow.down.fill", .blue,
                    id: "show-import"
                ) { importing = true }
            }
            .themedRows()
            if !problem.isEmpty {
                Text(problem).foregroundStyle(Color(theme.danger)).themedRows()
            }
        }
        .themedPage()
        .navigationTitle("SSH Keys")
        .navigationBarTitleDisplayMode(.inline)
        // It has its own buttons.
        .sheet(isPresented: $importing) { KeyImportView().environment(\.closeSheet, nil) }
    }

    private func choice(
        _ title: String, _ detail: String, _ symbol: String, _ tone: Tone, id: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            RowLabel(title: title, symbol: symbol, tone: tone, detail: detail).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func perform(_ work: () throws -> Void) {
        do {
            try work()
            name = ""
            problem = ""
            // The new key is above, behind nothing.
            naming = false
        } catch {
            problem = error.localizedDescription
        }
    }
}

private struct KeyImportView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var text = ""
    @State private var problem = ""
    @State private var choosingFile = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(
                        "Key name", text: $name, prompt: Text("Name").foregroundStyle(Color(theme.secondaryText)))
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("import-name")
                }
                .themedRows()
                Section {
                    TextEditor(text: $text)
                        .font(.footnote.monospaced())
                        .frame(minHeight: 160)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("import-text")
                        .overlay(alignment: .topLeading) {
                            if text.isEmpty {
                                // Where the editor puts its first line.
                                Text("-----BEGIN OPENSSH PRIVATE KEY-----")
                                    .font(.footnote.monospaced())
                                    .foregroundStyle(Color(theme.secondaryText))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                    ActionRow(title: "Choose a File…", symbol: "folder", id: "import-file") { choosingFile = true }
                } header: {
                    GroupTitle("Private key")
                } footer: {
                    GroupNote("Paste an OpenSSH private key that has no passphrase. It is saved in this device's Keychain and never leaves it.")
                }
                .themedRows()
                if !problem.isEmpty {
                    Text(problem)
                        .foregroundStyle(Color(theme.danger))
                        .accessibilityIdentifier("import-error")
                        .themedRows()
                }
            }
            .themedPage()
            .navigationTitle("Import Key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("import-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import", action: importText)
                        .disabled(text.isEmpty)
                        .accessibilityIdentifier("import-key")
                }
            }
            .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.data, .text]) { result in
                guard case .success(let url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), data.count < 100_000 {
                    text = String(decoding: data, as: UTF8.self)
                } else {
                    problem = "That file couldn't be read."
                }
            }
        }
    }

    private func importText() {
        do {
            _ = try model.keys.importKey(text, name: name)
            text = ""
            dismiss()
        } catch let error as KeyImportError {
            problem = error.message
        } catch {
            problem = error.localizedDescription
        }
    }
}

private struct KeyDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let key: SavedKey
    @State private var confirmingDelete = false

    var body: some View {
        Form {
            Section {
                NumberedSteps(
                    steps: [
                        SetupStep("Open a terminal on the computer you want to reach."),
                        SetupStep(
                            "Run this there once:", command: SSHKeyMaterial.installCommand(publicKeyLine: key.publicKey)),
                        SetupStep("Here, edit that computer and choose “\(key.name)” to sign in."),
                    ], commandID: "install-command", copyID: "copy-install-command")
                    .padding(.vertical, 8)
            } header: {
                GroupTitle("Add it to a computer")
            }
            .themedRows()
            Section {
                CopyableCommand(command: key.publicKey, textID: "public-key", copyID: "copy-public-key")
                    .padding(.vertical, 4)
            } header: {
                GroupTitle("Public key")
            } footer: {
                GroupNote("For services that ask for it, such as a cloud provider or GitHub. It is safe to share.")
            }
            .themedRows()
            Section {
                ActionRow(title: "Delete Key", symbol: "trash", isDestructive: true, id: "delete-key") {
                    confirmingDelete = true
                }
                    .confirmationDialog("Delete this key?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("Delete Key", role: .destructive) {
                            model.keys.delete(key.id)
                            dismiss()
                        }
                    } message: {
                        Text("Computers that use it won't be able to sign in until you pick another key.")
                    }
            }
            .themedRows()
        }
        .themedPage()
        .navigationTitle(key.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
