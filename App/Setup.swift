import SwiftUI
import UserNotifications

struct SigningProfile {
    let expires: Date?
    let team: String?

    init() {
        var profile: [String: Any]?
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: url),
           let start = data.range(of: Data("<?xml".utf8)),
           let end = data.range(of: Data("</plist>".utf8), in: start.upperBound..<data.endIndex) {
            profile = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound],
                                                                 format: nil) as? [String: Any]
        }
        expires = profile?["ExpirationDate"] as? Date
        team = (profile?["TeamIdentifier"] as? [String])?.first
    }

    var urgent: Bool { expires.map { $0.timeIntervalSinceNow < 48 * 3600 } ?? false }
}

enum CareReminders {
    static func reset(last: Date?) async {
        let center = UNUserNotificationCenter.current()
        let id = "care-missed"
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard UserDefaults.standard.bool(forKey: "careReminders"), let last else { return }
        let remaining = last.addingTimeInterval(4 * 86400).timeIntervalSinceNow
        guard remaining > 0 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Check your SideStore refresh"
        content.body = "Playdrop Care hasn’t checked in for four days. On Wi-Fi, run the shortcut and check My Apps in SideStore."
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: remaining, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

struct CareGuide: View {
    static let guide = URL(string: Care.project + "/blob/main/Setup.md")!
    static let shortcut = URL(string: Care.project + "/releases/latest/download/Playdrop-Care.shortcut")!
    @AppStorage("careReminders") private var reminders = false
    @AppStorage("lastCare") private var lastCare: Double = 0
    @State private var denied = false
    private let profile = SigningProfile()

    var body: some View {
        List {
            Section {
                Label("Playdrop Care", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.title2.bold()).foregroundStyle(Color.drop)
                Text("Refresh SideStore and its apps daily. Install a new Playdrop build only when needed.")
                if let expiry = profile.expires {
                    LabeledContent("Signed until", value: expiry.formatted())
                }
                if lastCare > 0 {
                    LabeledContent("Shortcut checked", value: Date(timeIntervalSince1970: lastCare).formatted())
                }
            }
            Section("1   Add the shortcut") {
                Text("Join Wi-Fi. Set up LocalDevVPN and confirm Refresh All Apps works in SideStore. Open the shortcut file in Files and tap Add Shortcut.")
                Link("Download Playdrop Care", destination: Self.shortcut)
                Text("If Shortcuts shows unknown actions, select this iPhone’s SideStore and Playdrop actions. The guide shows the exact order.")
                Link("Open setup guide", destination: Self.guide)
                ShareLink(item: Self.guide) { Label("Share setup guide", systemImage: "square.and.arrow.up") }
            }
            Section("2   Test once") {
                Text("Run Playdrop Care unlocked and allow the requested actions. Confirm both apps have fresh expiry dates in SideStore. An install can require a separate approval.")
            }
            Section("3   Schedule daily") {
                Text("In Shortcuts → Automation → + → Time of Day, choose a time on Wi-Fi. Select Daily and Run Immediately, then choose Playdrop Care.")
                Toggle("Warn after four missed days", isOn: $reminders)
                    .onChange(of: reminders) { _, enabled in
                        Task {
                            if enabled {
                                let granted = (try? await UNUserNotificationCenter.current()
                                    .requestAuthorization(options: [.alert, .sound])) ?? false
                                if !granted { reminders = false; denied = true; return }
                            }
                            await CareReminders.reset(last: lastCare > 0 ? Date(timeIntervalSince1970: lastCare) : nil)
                        }
                    }
                Text("The reminder starts after the first successful Playdrop check. It can’t confirm SideStore finished installing.").font(.footnote)
                if denied { Text("Allow notifications in iPhone Settings to use reminders.") }
            }
            Section("Optional Mac setup") {
                DisclosureGroup("Shortcut identifiers") {
                    Text("Use these only in the Mac shortcut maker if actions aren’t recognized.")
                    Text(profile.team ?? "Signing team unavailable")
                    Text(Bundle.main.bundleIdentifier ?? "")
                }.textSelection(.enabled)
            }
        }.navigationTitle("Automatic updates").navigationBarTitleDisplayMode(.inline)
    }
}
