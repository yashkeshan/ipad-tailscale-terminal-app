import TotominalKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct KeysSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            KeyListView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }.accessibilityIdentifier("keys-done")
                    }
                }
        }
    }
}

struct KeyListView: View {
    @Environment(\.appTheme) private var theme
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var problem = ""
    @State private var importing = false

    var body: some View {
        Form {
            Section("Keys on this device") {
                if model.keys.keys.isEmpty {
                    Text("No keys yet.").foregroundStyle(.secondary)
                }
                ForEach(model.keys.keys) { key in
                    NavigationLink {
                        KeyDetailView(key: key)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(key.name)
                            Text(key.inSecureEnclave ? "Secure Enclave · \(key.type.rawValue)" : key.type.rawValue)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("key-row-\(key.name)")
                }
            }
            .themedRows()
            Section {
                TextField("Key name", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("key-name")
                Button("Generate Ed25519 Key") {
                    perform { _ = try model.keys.generate(name: name) }
                }
                .accessibilityIdentifier("generate-key")
                if model.keys.enclaveAvailable {
                    Button("Generate in Secure Enclave (P-256)") {
                        perform { _ = try model.keys.generateInSecureEnclave(name: name) }
                    }
                    .accessibilityIdentifier("generate-enclave-key")
                }
                Button("Import a Private Key…") { importing = true }
                    .accessibilityIdentifier("show-import")
            } footer: {
                Text("A Secure Enclave key can never be read or copied off this device.")
            }
            .themedRows()
            if !problem.isEmpty {
                Text(problem).foregroundStyle(Color(theme.danger)).themedRows()
            }
        }
        .themedPage()
        .navigationTitle("SSH Keys")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $importing) { KeyImportView() }
    }

    private func perform(_ work: () throws -> Void) {
        do {
            try work()
            name = ""
            problem = ""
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
                TextField("Key name", text: $name)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("import-name")
                    .themedRows()
                Section("Paste an unencrypted OpenSSH private key") {
                    TextEditor(text: $text)
                        .font(.footnote.monospaced())
                        .frame(minHeight: 160)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("import-text")
                    Button("Choose a File…") { choosingFile = true }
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
    @State private var copied = ""

    var body: some View {
        Form {
            Section("Public key") {
                Text(key.publicKey)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .accessibilityIdentifier("public-key")
                Button("Copy Public Key") { copy(key.publicKey, "Public key copied.") }
                    .accessibilityIdentifier("copy-public-key")
            }
            .themedRows()
            Section {
                Text(SSHKeyMaterial.installCommand(publicKeyLine: key.publicKey))
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .accessibilityIdentifier("install-command")
                Button("Copy Command") {
                    copy(SSHKeyMaterial.installCommand(publicKeyLine: key.publicKey), "Command copied.")
                }
                .accessibilityIdentifier("copy-install-command")
            } header: {
                Text("Add it to a computer")
            } footer: {
                Text("Run this once on the computer you want to reach. \(copied)")
            }
            .themedRows()
            Section {
                Button("Delete Key", role: .destructive) { confirmingDelete = true }
                    .accessibilityIdentifier("delete-key")
                    .foregroundStyle(Color(theme.danger))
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
    }

    private func copy(_ text: String, _ message: String) {
        AppPasteboard.string = text
        copied = message
    }
}
