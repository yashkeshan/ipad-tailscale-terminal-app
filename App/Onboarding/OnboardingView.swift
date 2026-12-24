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
    /// Set by the window, so that Settings and Help can start the guided setup again.
    @Entry var guidedSetup: GuidedSetupAction?
}

/// Adding a computer in short steps: what it is, turning on SSH there, where it is, and how to
/// sign in. It saves through the same checks as the computer form, and nothing is added until
/// Connect.
struct OnboardingView: View {
    @Environment(\.isRoomy) private var isRoomy
    /// An iPhone Duo is short: closed, and also open on its side.
    @State private var isShort = false
    @FocusState private var focus: String?
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    private let firstRun: Bool
    let openPractice: @MainActor () -> Void
    /// Opens the plain form instead.
    let enterDetails: @MainActor () -> Void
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
        case welcome, what, turnOn, address, signIn
    }

    init(
        firstRun: Bool, openPractice: @escaping @MainActor () -> Void,
        enterDetails: @escaping @MainActor () -> Void,
        connect: @escaping @MainActor (HostProfile, String) -> Void, finish: @escaping @MainActor () -> Void
    ) {
        self.firstRun = firstRun
        self.openPractice = openPractice
        self.enterDetails = enterDetails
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
                    case .turnOn: turnOn
                    case .address: address
                    case .signIn: signIn
                    }
                }
                .padding(24)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onGeometryChange(for: Bool.self) { $0.size.height < 430 } action: { short in
                // The keyboard makes the other steps short too, but only the welcome changes.
                if step == .welcome { isShort = short }
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(step == .welcome ? .center : .top, for: .alignment)
            // A new step starts at its top.
            .id(step)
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

    /// Without the welcome for someone who has been here before.
    private var steps: [Step] { firstRun ? Step.allCases : Array(Step.allCases.dropFirst()) }

    private var header: some View {
        let place = steps.firstIndex(of: step) ?? 0
        return HStack {
            if place > 0 {
                Button { step = steps[place - 1] } label: {
                    Label("Back", systemImage: "chevron.backward").labelStyle(.titleAndIcon).accentText()
                        .frame(minWidth: 72, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("setup-back")
            } else {
                // Keeps the dots in the middle.
                Color.clear.frame(width: 72, height: 44)
            }
            Spacer()
            HStack(spacing: 8) {
                ForEach(steps, id: \.self) { each in
                    Capsule()
                        .fill(Color(theme.accent).opacity(each.rawValue <= step.rawValue ? 1 : 0.3))
                        .frame(width: each == step ? 24 : 8, height: 8)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(place + 1) of \(steps.count)")
            Spacer()
            Button(action: finish) {
                Text(firstRun ? "Skip" : "Cancel").accentText()
                    .frame(minWidth: 72, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("onboarding-done")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    @ViewBuilder private var footer: some View {
        switch step {
        case .welcome:
            VStack(spacing: 12) {
                mainButton("Add a computer", id: "onboarding-setup", enabled: true) { step = .what }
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
            VStack(spacing: 4) {
                mainButton("Continue", id: "setup-continue", enabled: draft != nil) { step = .turnOn }
                Button(action: enterDetails) {
                    Text("Enter details myself").accentText().frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("setup-manual")
            }
        case .turnOn:
            mainButton("Continue", id: "setup-continue", enabled: true) { step = .address }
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
        VStack(spacing: isShort ? 12 : 16) {
            AppMark(size: isShort ? 44 : 88)
            Text("Welcome to \(AppInfo.name)").font(isShort ? .title.bold() : .largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Reach your own computers from this device, over your home network or your VPN.")
                .foregroundStyle(Color(theme.secondaryText))
            VStack(alignment: .leading, spacing: isShort ? 8 : 20) {
                point("text.cursor", .green, "Suggestions as you type", "From your own history, the folder you are in and the tools you have there.")
                point("rectangle.on.rectangle", .blue, "Many sessions at once", isRoomy
                      ? "In tabs, side by side, or stacked." : "Keep several computers open in tabs.")
                point("lock.fill", .yellow, "Yours alone", "No account and no tracking. Passwords and keys stay on this device.")
            }
            .multilineTextAlignment(.leading)
            .padding(.top, isShort ? 4 : 16)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private func point(_ symbol: String, _ tone: Tone, _ title: String, _ detail: String) -> some View {
        HStack(alignment: isShort ? .center : .top, spacing: 16) {
            IconTile(symbol: symbol, tone: tone, size: isShort ? 32 : 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                if !isShort {
                    Text(detail).font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var what: some View {
        heading("What do you want to reach?", "We'll fill in the usual settings. You can change them later.")
        VStack(spacing: 12) {
            ForEach(SetupTemplate.all) { template in
                card(template)
            }
        }
    }

    @ViewBuilder private var turnOn: some View {
        if let template = draft?.template {
            heading(
                template.kind == .cloud ? "Check that SSH is on" : "Turn on SSH",
                "SSH lets this device sign in to the computer. Do this there once. If it's on already, just continue.")
            Card { NumberedSteps(steps: template.steps) }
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
            HStack(spacing: 16) {
                IconTile(symbol: template.symbol, tone: tone(of: template.kind), size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(template.title).font(.headline)
                    Text(template.summary).font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(Color(selected ? theme.accent : theme.separator))
                    .accessibilityHidden(true)
            }
            .padding(16)
            .background(Color(theme.surface), in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Color(selected ? theme.accent : theme.separator), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("setup-\(template.kind.rawValue)")
    }

    private func tone(of kind: SetupTemplate.Kind) -> Tone {
        switch kind {
        case .mac: .blue
        case .workstation: .magenta
        case .homeServer: .green
        case .cloud: .cyan
        }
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
            GroupNote(draft.route.detail)
            field(
                "Address", prompt: "Such as \(draft.template.routeExample(draft.route))", text: binding.address,
                id: "setup-address", next: "setup-user")
                .keyboardType(.URL)
            if let advice = draft.route.advice(for: draft.address) {
                Text(advice).font(.footnote).foregroundStyle(Color(theme.warning)).accessibilityIdentifier("setup-advice")
            }
            field("User name", prompt: "The account you use there", text: binding.username, id: "setup-user", next: "setup-name")
                .textContentType(.username)
            GroupNote(draft.template.usernameHint)
            field(
                "Name in \(AppInfo.name)", prompt: draft.suggestedName.isEmpty ? "Optional" : draft.suggestedName,
                text: binding.name, id: "setup-name")
            DisclosureGroup(isExpanded: $showsAdvanced) {
                VStack(alignment: .leading, spacing: 16) {
                    field("Port", prompt: "22", text: binding.port, id: "setup-port")
                        .keyboardType(.numbersAndPunctuation)
                    Toggle("Resume with tmux", isOn: binding.usesTmux)
                    GroupNote("Keeps work running if this device sleeps. tmux must be installed there, and suggestions pause inside it.")
                    Picker("Theme for this computer", selection: binding.themeID) {
                        Text("Same as app").tag(String?.none)
                        ForEach(Themes.all) { Text($0.name).tag(String?.some($0.id)) }
                    }
                    .themedMenu()
                }
                .padding(.top, 12)
            } label: {
                Text("Advanced").fontWeight(.medium).accentText()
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
                    .themedField()
                    .accessibilityIdentifier("setup-password")
                Toggle("Save password on this device", isOn: binding.savePassword)
            case .key:
                keyChoice(binding.keyID, kind: draft.template.kind)
            case .tailscale:
                Text("No password or key is sent.")
                Card {
                    NumberedSteps(steps: [
                        SetupStep("On the computer, turn on Tailscale SSH:", command: "sudo tailscale set --ssh")
                    ])
                }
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
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Run this once on the computer, before you connect:")
                    CopyableCommand(command: SSHKeyMaterial.installCommand(publicKeyLine: key.publicKey))
                    if kind == .cloud {
                        Text("Or add the public key in your provider's settings:")
                        CopyableCommand(command: key.publicKey)
                    }
                }
            }
        } else {
            Button {
                do {
                    selection.wrappedValue = try model.keys.generate(name: "\(UIDevice.current.model) key").id
                } catch {
                    problem = error.localizedDescription
                }
            } label: {
                Label("Create a key", systemImage: "key.fill").accentText().frame(maxWidth: .infinity, minHeight: 36)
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
    /// Return goes on to the `next` field, which the keyboard may cover.
    private func field(
        _ label: String, prompt: String, text: Binding<String>, id: String, next: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.medium)).accessibilityHidden(true)
            TextField(label, text: text, prompt: Text(prompt).foregroundStyle(Color(theme.secondaryText).opacity(0.8)))
                .themedField()
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: id)
                .submitLabel(next == nil ? .done : .next)
                .onSubmit { focus = next }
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
