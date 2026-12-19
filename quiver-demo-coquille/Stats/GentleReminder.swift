// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

/// One gentle reminder: a French title at A2, a plain English line under it, so it reads
/// at any level, and its own painting as the thumbnail.
nonisolated struct Nudge: Equatable, Sendable {
    let id: String
    let french: String
    let english: String
    /// The permanent ID of the painting in `fr.paintings.json`.
    let paintingID: String

    /// The four reminders, picked at random, never the same one twice in a row.
    static let all = [
        Nudge(id: "painting", french: "Le tableau du jour vous attend.",
              english: "Today’s painting is waiting for you. One sentence is enough.",
              paintingID: "le-the-du-matin"),
        Nudge(id: "sentence", french: "Une phrase en français ce soir ?",
              english: "Just one sentence in French tonight?",
              paintingID: "la-lampe-le-soir"),
        Nudge(id: "today", french: "Qu’est-ce qui s’est passé aujourd’hui ?",
              english: "What happened today? Write it in French.",
              paintingID: "ecrire-au-cafe"),
        Nudge(id: "noPressure", french: "Votre journal vous attend, sans pression.",
              english: "Your journal is waiting, no pressure.",
              paintingID: "le-repos-au-jardin"),
    ]

    /// A reminder other than `last`, at random.
    static func pick(after last: String?, using generator: inout some RandomNumberGenerator) -> Nudge {
        let choices = all.filter { $0.id != last }
        return choices.randomElement(using: &generator) ?? all[0]
    }
}

/// The rules behind the gentle reminder, kept free of the notification center so they test
/// with plain dates: silent while the learner writes, one nudge two days after the latest
/// entry at their usual hour, one more a week later if that's ignored, then nothing until
/// they write again.
nonisolated enum GentleReminderPlan {

    /// Days without writing before the first nudge: every other day at most.
    static let quietDays = 2
    /// Days to wait after an ignored nudge before the last one.
    static let backOffDays = 7
    /// Nudges sent for one quiet spell before the reminder goes silent.
    static let maximumNudges = 2
    /// Quiet hours: never before 8 am or after 9 pm.
    static let earliestHour = 8
    static let latestHour = 21
    /// The hour used until there are enough entries to show a habit.
    static let defaultHour = 20

    /// The hour the learner most often writes, from their last 20 entries. The most common
    /// hour beats the average, which would send a 7 am and 11 pm writer a nudge at 3 pm.
    static func usualHour(_ times: [Date], calendar: Calendar = .current) -> Int {
        let hours = times.sorted().suffix(20).map { calendar.component(.hour, from: $0) }
        guard hours.count >= 5 else { return defaultHour }
        let counts = Dictionary(grouping: hours, by: { $0 }).mapValues(\.count)
        // Ties go to the later hour, since most journals are written in the evening.
        let hour = counts.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key ?? defaultHour
        return min(max(hour, earliestHour), latestHour)
    }

    /// `days` after the day of `start`, at `hour`.
    static func fireDate(after start: Date, days: Int, hour: Int, calendar: Calendar = .current) -> Date? {
        guard let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: start)) else {
            return nil
        }
        return calendar.date(bySettingHour: min(max(hour, earliestHour), latestHour), minute: 0, second: 0, of: day)
    }

    /// When the next nudge should fire, or `nil` for none: no entries yet, or both nudges
    /// for this quiet spell already sent.
    ///
    /// - Parameters:
    ///   - latestEntry: When the learner last wrote.
    ///   - lastNudge: When the last nudge fired, if one has fired since `latestEntry`.
    ///   - sent: How many nudges have fired since `latestEntry`.
    static func nextFire(latestEntry: Date?, lastNudge: Date?, sent: Int, hour: Int,
                         now: Date, calendar: Calendar = .current) -> Date? {
        guard let latestEntry, sent < maximumNudges else { return nil }
        let start = sent == 0 ? latestEntry : (lastNudge ?? latestEntry)
        var fire = fireDate(after: start, days: sent == 0 ? quietDays : backOffDays, hour: hour, calendar: calendar)
        // A date already past, perhaps after the app was away a while, moves to the next
        // whole day at the usual hour rather than firing at once.
        while let date = fire, date <= now {
            fire = calendar.date(byAdding: .day, value: 1, to: date)
        }
        return fire
    }
}

/// Keeps at most one gentle reminder pending, as a local notification: no server, no push
/// token, nothing leaves the device. Saving an entry moves it two days out.
@MainActor
enum GentleReminder {

    /// The `AppStorage` key for the Settings toggle. Off until the learner turns it on.
    static let enabledKey = "gentleReminder"
    private static let requestID = "com.waynebishop.coquille.gentleReminder"
    private static let fireKey = "gentleReminder.fire"
    private static let sentKey = "gentleReminder.sent"
    private static let spellKey = "gentleReminder.latestEntry"
    private static let lastNudgeKey = "gentleReminder.lastNudge"
    private static let lastLineKey = "gentleReminder.lastLine"

    /// Replaces the pending reminder to match the journal. Called whenever the entries
    /// change, the toggle changes or the app comes back.
    static func reschedule(entries: [Journal.Entry], defaults: UserDefaults = .standard,
                           now: Date = .now, calendar: Calendar = .current) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [requestID])
        guard defaults.bool(forKey: enabledKey) else {
            defaults.removeObject(forKey: fireKey)
            return
        }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }

        let latest = entries.map(\.date).max()
        // A new entry starts a new quiet spell.
        let spell = defaults.double(forKey: spellKey)
        if let latest, latest.timeIntervalSince1970 != spell {
            defaults.set(latest.timeIntervalSince1970, forKey: spellKey)
            defaults.set(0, forKey: sentKey)
            defaults.removeObject(forKey: lastNudgeKey)
        }
        // A fire date in the past means the last nudge went out.
        let scheduled = defaults.double(forKey: fireKey)
        if scheduled > 0, scheduled <= now.timeIntervalSince1970,
           let latest, scheduled > latest.timeIntervalSince1970 {
            defaults.set(defaults.integer(forKey: sentKey) + 1, forKey: sentKey)
            defaults.set(scheduled, forKey: lastNudgeKey)
        }
        defaults.removeObject(forKey: fireKey)

        let lastNudge = defaults.double(forKey: lastNudgeKey)
        let hour = GentleReminderPlan.usualHour(entries.map { $0.created ?? $0.modified }, calendar: calendar)
        guard let fire = GentleReminderPlan.nextFire(
            latestEntry: latest, lastNudge: lastNudge > 0 ? Date(timeIntervalSince1970: lastNudge) : nil,
            sent: defaults.integer(forKey: sentKey), hour: hour, now: now, calendar: calendar) else { return }

        var generator = SystemRandomNumberGenerator()
        let nudge = Nudge.pick(after: defaults.string(forKey: lastLineKey), using: &generator)
        let content = UNMutableNotificationContent()
        content.title = nudge.french
        content.body = nudge.english
        content.userInfo = ["link": CoquilleRoute.writeLink]
        if let attachment = attachment(for: nudge) {
            content.attachments = [attachment]
        }
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: requestID, content: content, trigger: trigger))
            defaults.set(fire.timeIntervalSince1970, forKey: fireKey)
            defaults.set(nudge.id, forKey: lastLineKey)
        } catch {
            // Nothing is pending; the next change tries again.
        }
    }

    /// Asks for permission when the learner turns the reminder on, never at launch.
    /// Returns whether reminders can be shown.
    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
        return status == .authorized || status == .provisional
    }

    /// The painting as a small square image in the caches folder, since a notification
    /// attachment must be a file. The system moves the file when it's attached, so each
    /// call writes a fresh one.
    private static func attachment(for nudge: Nudge) -> UNNotificationAttachment? {
        guard let tableau = TableauCatalog.tableau(withID: nudge.paintingID),
              let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let renderer = ImageRenderer(content:
            Image(tableau.imageName).resizable().scaledToFill().frame(width: 200, height: 200).clipped())
        renderer.scale = 2
        guard let image = renderer.cgImage else { return nil }
        let url = folder.appendingPathComponent("reminder-\(UUID().uuidString).png")
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return try? UNNotificationAttachment(identifier: nudge.paintingID, url: url,
                                             options: [UNNotificationAttachmentOptionsTypeHintKey: UTType.png.identifier])
    }
}

/// Opens a new entry when the learner taps a reminder, through the same inbox as the
/// widget's links. Kept alive for the life of the app, since the center holds it weakly.
final class GentleReminderDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = GentleReminderDelegate()

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let link = response.notification.request.content.userInfo["link"] as? String ?? CoquilleRoute.writeLink
        await MainActor.run { RouteInbox.shared.link = link }
    }

    /// While Coquille is open, the learner is already here: no banner.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        []
    }
}

/// Keeps the gentle reminder in step with the journal, beside the widget publishing.
struct GentleReminderScheduling: ViewModifier {
    let journal: Journal
    @AppStorage(GentleReminder.enabledKey) private var isEnabled = false
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: journal.entries, initial: true) { reschedule() }
            .onChange(of: isEnabled) { reschedule() }
            .onChange(of: scenePhase) {
                if scenePhase == .active { reschedule() }
            }
    }

    private func reschedule() {
        let entries = journal.entries
        Task { await GentleReminder.reschedule(entries: entries) }
    }
}

/// The Settings section: one toggle, asked for permission only when it's turned on.
struct GentleReminderSection: View {
    @AppStorage(GentleReminder.enabledKey) private var isEnabled = false
    @State private var showsNotificationsOff = false

    var body: some View {
        Section {
            Toggle("Gentle reminder", isOn: $isEnabled)
                .onChange(of: isEnabled) { _, on in
                    guard on else { return }
                    Task {
                        let granted = await GentleReminder.requestPermission()
                        if !granted {
                            isEnabled = false
                            showsNotificationsOff = true
                        }
                    }
                }
        } header: {
            Text("Reminders")
        } footer: {
            if showsNotificationsOff {
                Text("Notifications are off for Coquille. Turn them on in Settings › Notifications, then try again.")
            } else {
                Text("After two days without writing, one short note in French at your usual time, with a painting. Never more than one, and it stops if you don't write.")
            }
        }
    }
}
