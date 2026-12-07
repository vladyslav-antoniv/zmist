/// The apps whose audio is "them" (1.0 spec §2.1): browsers, Zoom, Microsoft
/// Teams and Slack, all at once. Browser audio comes from helper processes,
/// whose bundle ids extend the app's (`com.google.Chrome.helper`).
public enum CallApps {
    static let bundlePrefixes = [
        "com.google.Chrome",
        "com.apple.Safari",
        "com.apple.WebKit",
        "company.thebrowser.Browser",
        "org.mozilla.firefox",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi",
        "us.zoom.xos",
        "com.microsoft.teams",
        "com.microsoft.teams2",
        "com.tinyspeck.slackmacgap",
        "ru.keepcoder.Telegram",
        "org.telegram.desktop",
        "com.hnc.Discord",
        "net.whatsapp.WhatsApp",
    ]

    public static func isCallApp(bundleID: String) -> Bool {
        bundlePrefixes.contains { prefix in
            bundleID == prefix || bundleID.hasPrefix(prefix + ".")
        }
    }
}
