import TotominalKit
import SwiftUI
import UIKit

/// Starts the guided setup of one window. Equal for the same window, so that views that read
/// it aren't redrawn each time the window is.
struct GuidedSetupAction: Equatable {
    let window: UUID
    let start: @MainActor () -> Void

    static func == (a: Self, b: Self) -> Bool { a.window == b.window }
}

extension EnvironmentValues {
    /// Set by the window, so that Help can start the guided setup again.
    @Entry var guidedSetup: GuidedSetupAction?
}

/// Guided setup in four short steps. It saves through the same checks as the computer form,
/// and nothing is added until Connect.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    let openPractice: @MainActor () -> Void
    /// Connects to the computer just saved, with the password typed here if there is one.
    let connect: @MainActor (HostProfile, String) -> Void
    let finish: @MainActor () -> Void

    @State private var step: Step
    @State private var draft: SetupDraft?
    @State private var password = ""
    @State private var showsAdvanced = false
    @State private var problem: String?
    @State private var legal: LegalPage?

    private enum LegalPage: Identifiable {
        case terms, privacy

        var id: Self { self }
    }

    private enum Step: Int, CaseIterable {
        case welcome, what, address, signIn
    }

    init(
        firstRun: Bool, openPractice: @escaping @MainActor () -> Void,
        connect: @escaping @MainActor (HostProfile, String) -> Void, finish: @escaping @MainActor () -> Void
    ) {
        self.openPractice = openPractice
        self.connect = connect
        self.finish = finish
        // Someone who asked for setup again doesn't need welcoming.
        _step = State(initialValue: firstRun ? .welcome : .what)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch step {
                    case .welcome: welcome
                    case .what: what
                    case .address: address
                    case .signIn: signIn
                    }
                }
                .padding(24)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(step == .welcome ? .center : .top, for: .alignment)
            footer.padding(.horizontal, 24).padding(.vertical, 16)
        }
        .themedPage()
        .alert("Not saved", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private static let agreement: AttributedString = {
        let text = "By continuing you agree to the [Terms of Use](\(AppInfo.terms)). See also the [Privacy Policy](\(AppInfo.privacy))."
        return (try? AttributedString(markdown: text)) ?? AttributedString(text)
    }()

    // MARK: Frame

    private var header: some View {
        HStack {
            Button("Back") {
                if let earlier = Step(rawValue: step.rawValue - 1) { step = earlier }
            }
            .frame(minWidth: 44, minHeight: 44)
            .opacity(step == .welcome ? 0 : 1)
            .disabled(step == .welcome)
            .accessibilityHidden(step == .welcome)
            .accessibilityIdentifier("setup-back")
            Spacer()
            HStack(spacing: 8) {
                ForEach(Step.allCases, id: \.self) { each in
                    Capsule()
                        .fill(Color(theme.accent).opacity(each.rawValue <= step.rawValue ? 1 : 0.3))
                        .frame(width: each == step ? 24 : 8, height: 8)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
            Spacer()
            Button("Skip", action: finish)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityIdentifier("onboarding-done")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    @ViewBuilder private var footer: some View {
        switch step {
        case .welcome:
            VStack(spacing: 12) {
                mainButton("Set up a computer", id: "onboarding-setup", enabled: true) { step = .what }
                Button {
                    openPractice()
                    finish()
                } label: {
                    Text("Just look around").frame(maxWidth: 360, minHeight: 36)
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("onboarding-practice")
                Text("Looking around opens a practice shell that runs on this device. Nothing in it is real.")
                    .font(.footnote)
                    .foregroundStyle(Color(theme.secondaryText))
                    .multilineTextAlignment(.center)
                Text(Self.agreement)
                    .font(.footnote)
                    .foregroundStyle(Color(theme.secondaryText))
                    .tint(Color(theme.accent))
                    .multilineTextAlignment(.center)
                    // The pages open here, so they can be read without a connection.
                    .environment(\.openURL, OpenURLAction { url in
                        legal = url == AppInfo.terms ? .terms : .privacy
                        return .handled
                    })
            }
            .sheet(item: $legal) { page in
                NavigationStack {
                    Group {
                        switch page {
                        case .terms: TermsView()
                        case .privacy: PrivacyView()
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { legal = nil }.accessibilityIdentifier("legal-done")
                        }
                    }
                }
            }
        case .what:
            mainButton("Continue", id: "setup-continue", enabled: draft != nil) { step = .address }
        case .address:
            mainButton("Continue", id: "setup-continue", enabled: draft != nil && draft?.addressProblem == nil) {
                chooseKeyIfOnlyOne()
                step = .signIn
            }
        case .signIn:
            mainButton("Connect", id: "setup-connect", enabled: draft != nil && draft?.problem == nil, action: save)
        }
    }

    private func mainButton(_ title: String, id: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ProminentLabel(title).fontWeight(.semibold).frame(maxWidth: 360, minHeight: 36)
        }
        .buttonStyle(.glassProminent)
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(Color(theme.secondaryText))
        }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(spacing: 16) {
            Image(systemName: "terminal")
                .font(.system(size: 56))
                .foregroundStyle(Color(theme.accent))
                .accessibilityHidden(true)
            Text("Welcome to \(AppInfo.name)").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text("Reach your own computers from this device, over your home network or your VPN.")
                .foregroundStyle(Color(theme.secondaryText))
            VStack(alignment: .leading, spacing: 20) {
                point("text.cursor", "Suggestions as you type", "From your own history and the folder you are in.")
                point("rectangle.on.rectangle", "Many sessions at once", UIDevice.current.userInterfaceIdiom == .phone
                      ? "Keep several computers open in tabs." : "In tabs, side by side, or stacked.")
                point("lock", "Yours alone", "No account and no tracking. Passwords and keys stay on this device.")
            }
            .multilineTextAlignment(.leading)
            .padding(.top, 16)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private func point(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Color(theme.accent))
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(Color(theme.secondaryText))
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var what: some View {
        heading("What do you want to reach?", "We'll fill in the usual settings. You can change them later.")
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
            ForEach(SetupTemplate.all) { template in
                card(template)
            }
        }
        if let template = draft?.template {
            Divider()
            Text("First, turn on SSH on that computer").font(.headline)
            ForEach(template.steps, id: \.self) { step in
                Text(step.text)
                if let command = step.command {
                    CopyableCommand(command: command)
                }
            }
        }
    }

    private func card(_ template: SetupTemplate) -> some View {
        let selected = draft?.template.kind == template.kind
        return Button {
            if !selected {
                draft = SetupDraft(template: template)
                password = ""
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: template.symbol).font(.title2).foregroundStyle(Color(theme.accent))
                    .padding(.bottom, 8)
                    .accessibilityHidden(true)
                Text(template.title).font(.headline)
                Text(template.summary).font(.subheadline).foregroundStyle(Color(theme.secondaryText))
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(theme.surface), in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(selected ? Color(theme.accent) : Color.secondary.opacity(0.3), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("setup-\(template.kind.rawValue)")
    }

    @ViewBuilder private var address: some View {
        if let binding = Binding($draft) {
            let draft = binding.wrappedValue
            heading("Where is it?", "How does this device reach it?")
            Picker("How to reach it", selection: binding.route) {
                ForEach(SetupRoute.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("setup-route")
            Text(draft.route.detail).font(.footnote)
            field(
                "Address", prompt: "Such as \(draft.template.routeExample(draft.route))", text: binding.address,
                id: "setup-address")
                .keyboardType(.URL)
            if let advice = draft.route.advice(for: draft.address) {
                Text(advice).font(.footnote).foregroundStyle(Color(theme.warning)).accessibilityIdentifier("setup-advice")
            }
            field("User name", prompt: "The account you use there", text: binding.username, id: "setup-user")
                .textContentType(.username)
            Text(draft.template.usernameHint).font(.footnote).foregroundStyle(Color(theme.secondaryText))
            field(
                "Name in \(AppInfo.name)", prompt: draft.suggestedName.isEmpty ? "Optional" : draft.suggestedName,
                text: binding.name, id: "setup-name")
            DisclosureGroup("Advanced", isExpanded: $showsAdvanced) {
                VStack(alignment: .leading, spacing: 12) {
                    field("Port", prompt: "22", text: binding.port, id: "setup-port")
                        .keyboardType(.numbersAndPunctuation)
                    Toggle("Resume with tmux", isOn: binding.usesTmux)
                    Text("Keeps work running if this device sleeps. tmux must be installed there, and suggestions pause inside it.")
                        .font(.footnote)
                        .foregroundStyle(Color(theme.secondaryText))
                    Picker("Theme for this computer", selection: binding.themeID) {
                        Text("Same as app").tag(String?.none)
                        ForEach(Themes.all) { Text($0.name).tag(String?.some($0.id)) }
                    }
                    .themedMenu()
                }
                .padding(.top, 8)
            }
            .accessibilityIdentifier("setup-advanced")
            if !draft.address.isEmpty, !draft.username.isEmpty, let problem = draft.addressProblem {
                Text(problem).foregroundStyle(Color(theme.danger)).accessibilityIdentifier("setup-problem")
            }
        }
    }

    @ViewBuilder private var signIn: some View {
        if let binding = Binding($draft) {
            let draft = binding.wrappedValue
            let choices = draft.template.signInChoices(route: draft.route)
            heading("How do you sign in?", "You'll connect to \(draft.profile.address).")
            Picker("Sign in with", selection: binding.signIn) {
                ForEach(choices, id: \.self) { choice in
                    Text(title(of: choice)).tag(choice)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("setup-sign-in")
            switch draft.signIn {
            case .password:
                SecureField("Password", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("setup-password")
                Toggle("Save password on this device", isOn: binding.savePassword)
            case .key:
                keyChoice(binding.keyID, kind: draft.template.kind)
            case .tailscale:
                Text("No password or key is sent. On the computer, turn on Tailscale SSH:")
                CopyableCommand(command: "sudo tailscale set --ssh")
            }
        }
    }

    @ViewBuilder private func keyChoice(_ selection: Binding<UUID?>, kind: SetupTemplate.Kind) -> some View {
        Text("A key is safer than a password. Its private half never leaves this device.")
        if !model.keys.keys.isEmpty {
            Picker("Key", selection: selection) {
                Text("None").tag(UUID?.none)
                ForEach(model.keys.keys) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            .accessibilityIdentifier("setup-key-picker")
            .themedMenu()
        }
        if let key = model.keys.keys.first(where: { $0.id == selection.wrappedValue }) {
            Text("Run this once on the computer, before you connect:")
            CopyableCommand(command: SSHKeyMaterial.installCommand(publicKeyLine: key.publicKey))
            if kind == .cloud {
                Text("Or add the public key in your provider's settings:")
                CopyableCommand(command: key.publicKey)
            }
        } else {
            Button("Create a key") {
                do {
                    selection.wrappedValue = try model.keys.generate(name: "\(UIDevice.current.model) key").id
                } catch {
                    problem = error.localizedDescription
                }
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("setup-create-key")
        }
    }

    // MARK: Actions

    private func title(of choice: SetupSignIn) -> String {
        switch choice {
        case .password: "Password"
        case .key: "Key"
        case .tailscale: "Tailscale SSH"
        }
    }

    /// The label stays in view once something is typed.
    private func field(_ label: String, prompt: String, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline.weight(.medium)).accessibilityHidden(true)
            TextField(label, text: text, prompt: Text(prompt))
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier(id)
        }
    }

    private func chooseKeyIfOnlyOne() {
        if draft?.keyID == nil, model.keys.keys.count == 1 { draft?.keyID = model.keys.keys.first?.id }
    }

    private func save() {
        guard let draft, draft.problem == nil else { return }
        let profile = draft.profile
        let secret = profile.auth == .password ? password : ""
        if let failure = model.save(profile, password: secret) {
            guard model.host(profile.id) != nil else {
                problem = failure
                return
            }
            // Saved, but without its password. Connecting will ask for it.
            model.tell(failure)
        }
        finish()
        connect(profile, secret)
    }
}

/// A command to run on the other computer, with a button that copies it.
struct CopyableCommand: View {
    @Environment(\.appTheme) private var theme
    let command: String
    @State private var copied = false

    var body: some View {
        HStack(spacing: 12) {
            Text(command)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(copied ? "Copied" : "Copy") {
                AppPasteboard.string = command
                copied = true
            }
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel(copied ? "Copied" : "Copy \(command.prefix(40))")
            .accessibilityIdentifier("setup-copy")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color(theme.surface), in: RoundedRectangle(cornerRadius: 12))
        .onChange(of: command) { copied = false }
    }
}
