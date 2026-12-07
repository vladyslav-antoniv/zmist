import Testing
@testable import ZmistCore

struct CallAppsTests {
    @Test func browserHelpersAndMeetingAppsAreTapped() {
        for bundleID in ["com.google.Chrome.helper", "com.google.Chrome.helper.Renderer", "us.zoom.xos", "com.microsoft.teams2", "com.tinyspeck.slackmacgap", "company.thebrowser.Browser.helper", "com.apple.WebKit.GPU"] {
            #expect(CallApps.isCallApp(bundleID: bundleID), "\(bundleID)")
        }
    }

    @Test func zmistItselfAndUnrelatedAppsAreNot() {
        for bundleID in ["io.github.vladyslav-antoniv.zmist", "com.apple.Music", "com.spotify.client", "com.google.Chromecast"] {
            #expect(!CallApps.isCallApp(bundleID: bundleID), "\(bundleID)")
        }
    }
}
