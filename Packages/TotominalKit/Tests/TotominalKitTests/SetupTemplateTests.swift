import Foundation
import Testing
@testable import TotominalKit

@Suite struct SetupTemplateTests {
    @Test func everyKindHasATemplateWithSteps() {
        #expect(SetupTemplate.all.map(\.kind) == SetupTemplate.Kind.allCases)
        for template in SetupTemplate.all {
            #expect(SetupTemplate.of(template.kind) == template)
            #expect(!template.title.isEmpty && !template.summary.isEmpty && !template.steps.isEmpty)
            #expect(template.suggestedPort == 22)
            if let theme = template.suggestedThemeID { #expect(Themes.all.contains { $0.id == theme }) }
        }
    }

    @Test func theInstructionsAreTheRightOnes() {
        func commands(_ kind: SetupTemplate.Kind) -> [String] { SetupTemplate.of(kind).steps.compactMap(\.command) }
        let linux = ["sudo apt install openssh-server", "sudo systemctl enable --now ssh"]
        #expect(commands(.workstation) == linux)
        #expect(commands(.homeServer) == ["sudo raspi-config"] + linux)
        #expect(commands(.mac).isEmpty)
        #expect(SetupTemplate.of(.mac).steps[0].text.contains("System Settings > General > Sharing"))
        #expect(SetupTemplate.of(.mac).steps[0].text.contains("Remote Login"))
        #expect(SetupTemplate.of(.homeServer).steps[0].text.contains("Interface Options > SSH"))
    }

    @Test func tailscaleSignInNeedsAVPNAndNotAMac() {
        #expect(SetupTemplate.of(.workstation).signInChoices(route: .vpn).contains(.tailscale))
        #expect(!SetupTemplate.of(.workstation).signInChoices(route: .localNetwork).contains(.tailscale))
        #expect(!SetupTemplate.of(.mac).signInChoices(route: .vpn).contains(.tailscale))
    }

    @Test func addressesThatDoNotFitTheRouteGetAdvice() {
        for good in ["studio.local", "192.168.1.20", "10.0.0.2", "fe80::1", ""] {
            #expect(SetupRoute.localNetwork.advice(for: good) == nil, "\(good)")
        }
        #expect(SetupRoute.localNetwork.advice(for: "100.64.0.10") != nil)
        #expect(SetupRoute.localNetwork.advice(for: "studio")?.contains("studio.local") == true)
        for good in ["studio", "100.64.0.10", "studio.tail0000.ts.net", "[fd7a:115c::1]", "box.example.com"] {
            #expect(SetupRoute.vpn.advice(for: good) == nil, "\(good)")
        }
        #expect(SetupRoute.vpn.advice(for: "studio.local") != nil)
        for good in ["server.example.com", "203.0.113.7", "2001:db8::1", "172.32.0.1"] {
            #expect(SetupRoute.publicAddress.advice(for: good) == nil, "\(good)")
        }
        for bad in ["studio", "192.168.0.4", "172.16.0.1", "100.100.1.1", "nas.local"] {
            #expect(SetupRoute.publicAddress.advice(for: bad) != nil, "\(bad)")
        }
    }

    @Test func aDraftFillsInWhatItCan() {
        var draft = SetupDraft(template: .of(.workstation))
        #expect(draft.addressProblem != nil)
        draft.address = " spark.local "
        #expect(draft.addressProblem == "Enter a user name.")
        draft.username = "me "
        #expect(draft.addressProblem == nil)
        #expect(draft.problem == "Choose or create a key.")
        let key = UUID()
        draft.keyID = key
        #expect(draft.problem == nil)
        let profile = draft.profile
        #expect(profile.name == "spark" && profile.hostname == "spark.local" && profile.username == "me")
        #expect(profile.auth == .key(key) && profile.port == 22 && profile.tmuxSession == nil)
        #expect(!profile.savePassword)
        #expect(profile.id == draft.profile.id)
        #expect(profile.validationError == nil)
    }

    @Test func namesPortsAndSignInAreRespected() {
        var draft = SetupDraft(template: .of(.mac))
        draft.address = "192.168.1.9"
        draft.username = "me"
        #expect(draft.suggestedName == "192.168.1.9")
        draft.name = " Desk "
        #expect(draft.profile.name == "Desk")
        #expect(draft.profile.auth == .password && draft.profile.savePassword)
        // A choice the route no longer allows falls back to the usual one.
        draft.route = .vpn
        draft.signIn = .tailscale
        #expect(draft.profile.auth == .password)
        draft.port = "no"
        #expect(draft.addressProblem == "The port must be between 1 and 65535.")

        var cloud = SetupDraft(template: .of(.cloud))
        #expect(cloud.username.isEmpty && cloud.route == .publicAddress)
        cloud.username = "ubuntu"
        cloud.route = .vpn
        cloud.signIn = .tailscale
        cloud.address = "box"
        #expect(cloud.profile.auth == .none && cloud.problem == nil)
    }
}
