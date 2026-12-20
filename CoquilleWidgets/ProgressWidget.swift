// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI
import WidgetKit

// MARK: - Timeline

struct ProgressEntry: TimelineEntry {
    let date: Date
    /// `nil` before the app's first write.
    let snapshot: ProgressSnapshot?
}

/// Reads the snapshot the app wrote. A second entry just after midnight moves "today" and
/// the week on, and brings the next painting, with no app launch.
struct ProgressProvider: TimelineProvider {

    func placeholder(in context: Context) -> ProgressEntry {
        ProgressEntry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (ProgressEntry) -> Void) {
        completion(ProgressEntry(date: .now, snapshot: context.isPreview ? .sample : ProgressSnapshot.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ProgressEntry>) -> Void) {
        let now = Date.now
        let calendar = Calendar.current
        let snapshot = ProgressSnapshot.read()
        let entry = ProgressEntry(date: now, snapshot: snapshot)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
              let midnight = calendar.date(byAdding: .minute, value: 1, to: tomorrow) else {
            completion(Timeline(entries: [entry], policy: .atEnd))
            return
        }
        completion(Timeline(entries: [entry, ProgressEntry(date: midnight, snapshot: snapshot)], policy: .after(midnight)))
    }
}

// MARK: - Widget

/// The learner's week of French, as a little daily motivation. Every size uses Le tableau
/// du jour's layout, and a tap anywhere opens a new entry.
struct ProgressWidget: Widget {
    static let kind = "com.waynebishop.coquille.progress"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ProgressProvider()) { entry in
            ProgressWidgetView(entry: entry)
        }
        // Every face pads its own text and runs its painting to the edge, as in Le tableau
        // du jour; the system's margins would frame the painting in white.
        .contentMarginsDisabled()
        .configurationDisplayName("Mon français")
        .description("Your week of French, with one of Coquille's paintings each day.")
        #if os(iOS)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
        #else
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        #endif
    }
}

/// Picks the face for the widget's size. Every face opens a new entry when tapped.
struct ProgressWidgetView: View {
    let entry: ProgressEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        face
            .widgetURL(URL(string: CoquilleRoute.writeLink))
    }

    @ViewBuilder private var face: some View {
        switch family {
        case .systemMedium:
            ProgressMediumFace(entry: entry).containerBackground(TableauColor.ground, for: .widget)
        case .systemLarge:
            ProgressLargeFace(entry: entry).containerBackground(TableauColor.ground, for: .widget)
        #if os(iOS)
        case .accessoryCircular:
            ProgressCircularFace(entry: entry).containerBackground(for: .widget) { AccessoryWidgetBackground() }
        case .accessoryRectangular:
            ProgressRectangularFace(entry: entry).containerBackground(for: .widget) { AccessoryWidgetBackground() }
        #endif
        default:
            ProgressSmallFace(entry: entry).containerBackground(TableauColor.shade, for: .widget)
        }
    }
}

// MARK: - Paintings and words

/// One painting theme per face, a new painting from it each day.
enum FacePainting {
    /// La semaine: maison. Mot à revoir: gens. Mon français: merveilles.
    static func of(theme: String, on date: Date, calendar: Calendar = .current) -> Tableau? {
        let paintings = TableauCatalog.available.filter { $0.theme == theme }
        guard !paintings.isEmpty else { return nil }
        // The day number picks the painting, so it changes at midnight with the second entry.
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        return paintings[day % paintings.count]
    }
}

/// The short French on the faces, kept at A1 like Le tableau du jour.
enum ProgressWords {
    static let thisWeek = "CETTE SEMAINE"
    static let toReview = "MOT À REVOIR"
    static let firstEntry = "Votre première entrée"

    static func written(_ words: Int) -> String {
        words == 1 ? "1 mot écrit" : "\(words.formatted()) mots écrits"
    }

    static func streak(_ days: Int) -> String {
        days == 1 ? "Série · 1 jour" : "Série · \(days) jours"
    }

    static func corrected(_ times: Int) -> String {
        times == 1 ? "Corrigé 1 fois" : "Corrigé \(times) fois"
    }

    /// The French weekday initial: L M M J V S D.
    static func initial(of date: Date, calendar: Calendar = .current) -> String {
        ["D", "L", "M", "M", "J", "V", "S"][(calendar.component(.weekday, from: date) - 1) % 7]
    }
}

/// The week's words as seven bars, today last. A day with no writing is a short pale bar.
private struct WeekBars: View {
    let days: [(date: Date, words: Int, wrote: Bool)]
    var height: Double
    var barColor: Color
    var emptyColor: Color
    var showInitials = false
    var initialColor: Color = TableauColor.secondary

    var body: some View {
        let peak = max(80, days.map(\.words).max() ?? 0)
        VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(days.indices, id: \.self) { index in
                    let words = days[index].words
                    let wrote = days[index].wrote
                    // A day with a checked sentence but no saved words still counts, as
                    // in the streak: it gets the shortest written bar.
                    RoundedRectangle(cornerRadius: 3)
                        .fill(wrote ? barColor : emptyColor)
                        .frame(height: wrote ? max(height * 0.3, height * Double(words) / Double(peak)) : height * 0.25)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: height, alignment: .bottom)
            if showInitials {
                HStack(spacing: 5) {
                    ForEach(days.indices, id: \.self) { index in
                        Text(ProgressWords.initial(of: days[index].date))
                            .font(.plexSans(11, weight: index == days.count - 1 ? .medium : .regular, relativeTo: .caption2))
                            .foregroundStyle(index == days.count - 1 ? TableauColor.ink : initialColor)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Home Screen

/// La semaine: the painting edge to edge, the week's words in white over a dark fade.
struct ProgressSmallFace: View {
    let entry: ProgressEntry

    var body: some View {
        FilledPainting(tableau: FacePainting.of(theme: "maison", on: entry.date))
            .overlay(alignment: .bottomLeading) { caption }
    }

    private var caption: some View {
        let words = entry.snapshot?.wordsThisWeek(asOf: entry.date) ?? 0
        return VStack(alignment: .leading, spacing: 3) {
            MonoLabel(text: ProgressWords.thisWeek).opacity(0.85)
            Text(entry.snapshot == nil ? ProgressWords.firstEntry : ProgressWords.written(words))
                .font(.plexSans(16, weight: .medium, relativeTo: .headline))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .contentTransition(.numericText())
            if let snapshot = entry.snapshot {
                WeekBars(days: snapshot.lastDays(7, endingOn: entry.date), height: 16,
                         barColor: .white, emptyColor: .white.opacity(0.35))
                    .padding(.top, 3)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .padding(.top, 36)
        .background {
            LinearGradient(stops: [.init(color: TableauColor.shade.opacity(0.92), location: 0.45),
                                   .init(color: TableauColor.shade.opacity(0), location: 1)],
                           startPoint: .bottom, endPoint: .top)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Mot à revoir with Pro, or the week without: the painting on the left at 44%, the card beside it.
struct ProgressMediumFace: View {
    let entry: ProgressEntry

    private var word: ProgressSnapshot.TrickyWord? {
        guard let snapshot = entry.snapshot, snapshot.hasPro, !snapshot.trickyWords.isEmpty else { return nil }
        // A new word each day from the top five.
        let day = Calendar.current.ordinality(of: .day, in: .era, for: entry.date) ?? 0
        return snapshot.trickyWords[day % snapshot.trickyWords.count]
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                FilledPainting(tableau: FacePainting.of(theme: word == nil ? "maison" : "gens", on: entry.date))
                    .frame(width: proxy.size.width * 0.44)
                VStack(alignment: .leading, spacing: 0) {
                    if let word {
                        VStack(alignment: .leading, spacing: 5) {
                            MonoLabel(text: ProgressWords.toReview).foregroundStyle(TableauColor.secondary)
                            Text(word.word)
                                .font(.plexSans(17, weight: .medium, relativeTo: .headline))
                                .foregroundStyle(TableauColor.ink)
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                            Text(ProgressWords.corrected(word.times))
                                .font(.plexSans(12, relativeTo: .caption))
                                .foregroundStyle(TableauColor.secondary)
                        }
                    } else {
                        weekCard
                    }
                    Spacer(minLength: 4)
                    TapToWrite()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private var weekCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            MonoLabel(text: ProgressWords.thisWeek).foregroundStyle(TableauColor.secondary)
            Text(entry.snapshot == nil ? ProgressWords.firstEntry : ProgressWords.written(entry.snapshot?.wordsThisWeek(asOf: entry.date) ?? 0))
                .font(.plexSans(17, weight: .medium, relativeTo: .headline))
                .foregroundStyle(TableauColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let snapshot = entry.snapshot {
                Text(ProgressWords.streak(snapshot.streak(asOf: entry.date)))
                    .font(.plexSans(12, relativeTo: .caption))
                    .foregroundStyle(TableauColor.secondary)
            }
        }
    }
}

/// Mon français: the painting across the top at 42%, the week, the streak and, with Pro,
/// the word to review and the weak spot.
struct ProgressLargeFace: View {
    let entry: ProgressEntry

    var body: some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                FilledPainting(tableau: FacePainting.of(theme: "merveilles", on: entry.date))
                    .frame(height: proxy.size.height * 0.42)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .lastTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            MonoLabel(text: ProgressWords.thisWeek).foregroundStyle(TableauColor.secondary)
                            Text(entry.snapshot == nil ? ProgressWords.firstEntry : ProgressWords.written(entry.snapshot?.wordsThisWeek(asOf: entry.date) ?? 0))
                                .font(.plexSans(17, weight: .medium, relativeTo: .headline))
                                .foregroundStyle(TableauColor.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 8)
                        if let snapshot = entry.snapshot {
                            Text(ProgressWords.streak(snapshot.streak(asOf: entry.date)))
                                .font(.plexSans(12, relativeTo: .caption))
                                .foregroundStyle(TableauColor.secondary)
                        }
                    }
                    if let snapshot = entry.snapshot {
                        WeekBars(days: snapshot.lastDays(7, endingOn: entry.date), height: 28,
                                 barColor: TableauColor.blue, emptyColor: TableauColor.secondary.opacity(0.25),
                                 showInitials: true)
                    }
                    if let snapshot = entry.snapshot, snapshot.hasPro {
                        Divider()
                        if let word = snapshot.trickyWords.first {
                            row(ProgressWords.toReview, word.word)
                        }
                        if let spot = snapshot.weakSpot(asOf: entry.date) {
                            row("POINT FAIBLE", "\(spot.label) · \(spot.count)")
                        }
                    }
                    Spacer(minLength: 2)
                    TapToWrite()
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 14)
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            MonoLabel(text: label).foregroundStyle(TableauColor.secondary).frame(width: 96, alignment: .leading)
            Text(value)
                .font(.plexSans(13, weight: .medium, relativeTo: .subheadline))
                .foregroundStyle(TableauColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

// MARK: - Lock Screen

#if os(iOS)
/// The streak in days, inside a ring that fills over a week of it.
struct ProgressCircularFace: View {
    let entry: ProgressEntry

    var body: some View {
        // The ring and its centre measure the same thing: the streak, full at a week.
        let streak = entry.snapshot?.streak(asOf: entry.date) ?? 0
        Gauge(value: Double(min(streak, 7)), in: 0...7) {
            Text("Série")
        } currentValueLabel: {
            Text("\(streak)j")
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }
}

/// The week's words and today's state, in the system's tint.
struct ProgressRectangularFace: View {
    let entry: ProgressEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Coquille")
                .font(.plexSans(15, weight: .medium, relativeTo: .headline))
            Text("\(entry.snapshot?.wordsThisWeek(asOf: entry.date) ?? 0) mots cette semaine")
                .font(.plexSans(14, relativeTo: .body))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(entry.snapshot?.wroteOn(entry.date) == true ? "Écrit aujourd'hui" : "Pas encore écrit aujourd'hui")
                .font(.plexSans(14, relativeTo: .body))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        // The widget's margins are off, so this keeps the text off the edge, as in
        // Le tableau du jour's Lock Screen face.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
    }
}
#endif

#Preview("Small", as: .systemSmall) {
    ProgressWidget()
} timeline: {
    ProgressEntry(date: .now, snapshot: .sample)
}

#Preview("Large", as: .systemLarge) {
    ProgressWidget()
} timeline: {
    ProgressEntry(date: .now, snapshot: .sample)
}
