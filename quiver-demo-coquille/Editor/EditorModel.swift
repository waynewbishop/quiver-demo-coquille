// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import SwiftUI
import Observation

/// The editor's state: the learner's text, the issues found in it, and the gate
/// that keeps play and English locked until every error is fixed or ignored.
@Observable
final class EditorModel {

    /// What the English area shows.
    enum English: Equatable {
        case idle
        case translating
        case translated(String)
        case unavailable(String)
    }

    // MARK: - State

    /// The learner's text, carrying the underline styling for each issue.
    var text = AttributedString()
    var selection = AttributedTextSelection()
    var isEnglishOn = false {
        didSet {
            // Linting refreshes the English itself; otherwise refresh it here.
            if !lintIfStale() {
                refreshEnglish()
            }
        }
    }
    /// Whether suggestion-level issues are shown at all.
    var showsSuggestions = true {
        didSet { applyStyling() }
    }

    private(set) var issues: [Issue] = []
    private(set) var ignoredKeys: Set<String> = []
    private(set) var selectedIssueID: String?
    private(set) var english = English.idle
    private(set) var loadFailure: String?
    /// The phrasebook, empty until the language pack loads.
    private(set) var phrases: [Phrase] = []
    /// The hand-checked notes Explain shows for false friends and idioms, `nil` until the pack loads.
    private(set) var checkedNotes: CheckedNotes?
    /// The phrasebook phrase last read aloud, if any.
    private(set) var speakingPhraseID: String?
    /// The supplied title and hidden nudge while an exercise draft is open.
    private(set) var exerciseTitle: String?
    private(set) var exerciseHint: String?

    let narrator: any Narrator
    /// Reads phrasebook phrases. It's separate from `narrator`, whose word highlight tracks the
    /// editor's text, and each one stops the other so two voices never overlap.
    let phraseNarrator: any Narrator
    let stats: StatsStore
    /// The saved entries, or `nil` in tests that don't need them.
    let journal: Journal?
    /// Where the writing is kept between launches, or `nil` to keep it only in memory.
    let workspace: Workspace?
    /// What the editor has open: unsaved writing, or a saved entry.
    private(set) var document = EditorDocument.unsaved
    /// The text the open entry was last saved with, or what unsaved writing started
    /// from: a new entry's opening lines, or nothing.
    private(set) var savedText = ""

    @ObservationIgnored private var linter: Linter?
    /// Whether the French pack has loaded, so the linter can check text.
    private(set) var isReady = false
    /// Whether initial restoration has finished, including when the language pack fails.
    private(set) var hasFinishedLoading = false
    /// The text last kept in `workspace`, so unchanged text isn't written again.
    @ObservationIgnored private var bufferedText: String?
    /// Whether the last attempt to keep the writing between launches failed. The next
    /// lint or `saveNow()` tries again, since `bufferedText` still holds the last success.
    private(set) var cannotKeepDraft = false
    /// The day a new entry's file is named for, set by New Entry.
    @ObservationIgnored private var entryDate = Date.now
    /// The exact text the current English translation was made from, so a postcard never
    /// pairs new French with English from before the last edit.
    @ObservationIgnored private var englishSource: String?
    @ObservationIgnored private var translator: (any Translator)?
    /// The exact text the current `issues` describe.
    @ObservationIgnored private var lintedText = ""
    /// The text last seen by `textDidChange`, to tell typing from styling changes.
    @ObservationIgnored private var observedText = ""
    @ObservationIgnored private var lintTask: Task<Void, Never>?
    /// Whether the editor holds Try an example, whose mistakes aren't the learner's.
    /// It ends once the example's opening sentence is gone: cleared, deleted, or typed over.
    /// Observed, so Save's note about the example follows it.
    private var isRehearsal = false
    @ObservationIgnored private var translationTask: Task<Void, Never>?

    /// How long typing must pause before the text is linted.
    static let lintDelay = Duration.milliseconds(400)

    /// Creates a model. Without a `linter`, the French pack loads in `load()`; tests
    /// pass their own linter, narrator and in-memory stats instead. The app passes a
    /// `journal` for saved entries and a `workspace` to keep unsaved work between launches.
    init(
        stats: StatsStore = StatsStore(),
        journal: Journal? = nil,
        workspace: Workspace? = nil,
        narrator: any Narrator = SpeechNarrator(language: "fr-FR"),
        phraseNarrator: any Narrator = SpeechNarrator(language: "fr-FR"),
        linter: Linter? = nil,
        translator: (any Translator)? = nil
    ) {
        self.stats = stats
        self.journal = journal
        self.workspace = workspace
        self.narrator = narrator
        self.phraseNarrator = phraseNarrator
        self.linter = linter
        self.translator = translator
    }

    // MARK: - Derived state

    /// The open entry's file, or `nil` for unsaved writing.
    var fileURL: URL? {
        if case .entry(let url) = document { url } else { nil }
    }

    /// Whether the writing has changed since it was last saved, or for unsaved writing,
    /// since it started: a new entry's opening lines alone aren't a change.
    var isEdited: Bool {
        plainText != savedText
    }

    /// Whether moving to other writing would lose work, so the learner should first
    /// choose Save or Don't Save, as in the Notebook. The example isn't the learner's
    /// work, and empty unsaved writing has nothing to lose.
    var needsSaveDecision: Bool {
        canSave && isEdited && (document != .unsaved || hasText)
    }

    /// Whether Save can keep this writing: anything but the example, once there's French.
    var canSave: Bool {
        !isRehearsal && (hasText || fileURL != nil)
    }

    /// Whether the editor holds the example. Save stays active for it, but explains that
    /// the example isn't kept and offers to keep the corrected text as a new entry.
    var isExample: Bool {
        isRehearsal && hasText
    }

    /// Whether the Save button is active: for writing Save can keep, or for the example,
    /// so a learner who tries to save it learns why it isn't kept instead of meeting a dim button.
    var offersSave: Bool {
        canSave || isExample
    }

    /// Makes the example the learner's own unsaved writing, so Save can keep their corrected
    /// version as a new entry. Its earlier mistakes were the example's, so none count as theirs.
    func keepExampleAsOwnWriting() {
        guard isRehearsal else { return }
        isRehearsal = false
        currentExampleIndex = nil
    }

    /// Whether any text is selected, for Cut and Copy.
    var hasSelection: Bool {
        guard case .ranges(let ranges) = selection.indices(in: text) else { return false }
        return ranges.ranges.contains { !$0.isEmpty }
    }

    /// Selects all the writing, for the More menu's Select All on iPhone.
    func selectAll() {
        selection = AttributedTextSelection(range: text.startIndex..<text.endIndex)
    }

    /// Whether Save first asks for a title, as it does for writing not yet in the journal.
    var saveNeedsTitle: Bool {
        fileURL == nil
    }

    /// The learner's text without styling.
    var plainText: String {
        String(text.characters)
    }

    /// The painting the text's painting line names, or `nil` without one.
    var tableau: Tableau? {
        PaintingLine.tableau(in: plainText)
    }

    /// The painting of the daily prompt this writing started from, which the picker
    /// opens on: the first prompt whose English note is in the text.
    var promptTableau: Tableau? {
        let text = plainText
        return PromptCatalog.bundled()
            .first { text.contains("// \($0.text)") }
            .flatMap(TableauCatalog.tableau(for:))
    }

    /// What Share as Postcard shows, or `nil` without a painting or French to send.
    ///
    /// The English comes along only when it was translated from exactly this text.
    var postcardContent: PostcardContent? {
        guard let tableau, hasFrench else { return nil }
        // The pane shows the translation's Markdown as formatting; a postcard has just the words.
        let translation: String? = if case .translated(let text) = english, englishSource == plainText { Markdown.plain(text) } else { nil }
        return PostcardContent(
            tableau: tableau,
            french: PostcardContent.backText(from: plainText),
            english: translation,
            date: postcardDate,
            entryTitle: postcardEntryTitle
        )
    }

    /// The saved entry's title, which names the postcard's files, or `nil` for unsaved or
    /// untitled writing.
    private var postcardEntryTitle: String? {
        guard case .entry(let url) = document else { return nil }
        return journal?.entry(at: url)?.title ?? Journal.title(of: url)
    }

    /// The day the postmark shows: a saved entry's date from its file name, else the
    /// day the unsaved writing will be saved for.
    private var postcardDate: Date {
        if case .entry(let url) = document, let entry = journal?.entry(at: url) {
            return entry.date
        }
        return entryDate
    }

    /// A line for the Save question when the painting changed since the last save, or `nil`.
    var paintingChange: String? {
        let saved = PaintingLine.tableau(in: savedText)
        guard saved != tableau else { return nil }
        return tableau == nil ? "The painting was removed." : "The painting was changed."
    }

    /// The French alone: the text with every note, quoted name and Markdown symbol blanked out, each
    /// character at the same offset as in `plainText`.
    var frenchText: String {
        Self.frenchOnly(plainText)
    }

    /// `text` with every note, quoted name and Markdown symbol blanked out, each character at the same offset.
    private static func frenchOnly(_ text: String) -> String {
        Markdown.masked(Quotes.masked(Notes.masked(text)))
    }

    /// Issues not ignored, and not suggestions when suggestions are hidden.
    var visibleIssues: [Issue] {
        issues.filter { !ignoredKeys.contains($0.ignoreKey) && (showsSuggestions || $0.severity != .suggestion) }
    }

    /// Unresolved issues that block play and English.
    var blockingIssues: [Issue] {
        visibleIssues.filter { $0.severity.blocksPlayback }
    }

    /// Unresolved warnings, which never block.
    var warnings: [Issue] {
        visibleIssues.filter { $0.severity == .warning }
    }

    /// Whether `issues` describe the text as it is now, rather than before the last edit.
    var isLintCurrent: Bool {
        plainText == lintedText
    }

    /// Like a compiler, nothing runs until the French is correct.
    ///
    /// Between an edit and its lint, this still reflects the previous text, so the
    /// lock doesn't flicker while typing. Play and English lint first instead.
    var isLocked: Bool {
        !blockingIssues.isEmpty
    }

    /// Whether there is any writing at all, French or notes, to save, export or start over from.
    var hasText: Bool {
        plainText.contains(where: \.isLetter)
    }

    /// Whether the page is truly empty: nothing typed but spaces and line breaks. The
    /// placeholder and the starter buttons show only then, so a note marker on its own,
    /// such as /* */ or //, hides them as soon as it's typed.
    var isEmptyPage: Bool {
        plainText.allSatisfy(\.isWhitespace)
    }

    /// Whether there is any French outside the notes to play or translate.
    var hasFrench: Bool {
        frenchText.contains(where: \.isLetter)
    }

    /// The issue whose card is open.
    var selectedIssue: Issue? {
        visibleIssues.first { $0.id == selectedIssueID }
    }

    /// The keywords that could finish the review marker at the caret, if one is being typed.
    var offeredMarkerKeywords: [String] {
        guard let caret = caretOffset() else { return [] }
        return Notes.markerBeingCompleted(at: caret, in: plainText)?.keywords ?? []
    }

    /// What the finished keyword of the review marker at the caret tells the reviewer, if any.
    var markerDescription: String? {
        guard let caret = caretOffset() else { return nil }
        return Notes.markerDescription(at: caret, in: plainText)
    }

    // MARK: - Loading

    /// Loads the French pack off the main actor, then wires up the linter and translator.
    func load() async {
        guard linter == nil else {
            hasFinishedLoading = true
            return
        }
        restore()
        defer { hasFinishedLoading = true }
        do {
            let pack = try await Task.detached { try LanguagePack.french() }.value
            linter = Linter(
                spellChecker: SystemSpellChecker(language: pack.spellCheckerLanguage),
                grammar: pack.grammar,
                lexicon: pack.lexicon,
                explanations: pack.explanations
            )
            translator = AppleTranslator(source: pack.language, target: Locale.Language(identifier: "en"))
            isReady = true
            phrases = pack.phrases
            checkedNotes = pack.checkedNotes
            lintNow()
        } catch {
            loadFailure = "The French language pack couldn't be loaded: \(error.localizedDescription)"
        }
    }

    // MARK: - Editing

    /// Schedules a lint after the learner stops typing. Styling-only changes are ignored.
    func textDidChange() {
        closeBlockNoteAfterReturn()
        let plain = plainText
        guard plain != observedText else { return }
        observedText = plain
        selectedIssueID = nil
        narrator.stop()
        // Notes turn grey as they're typed, as in an IDE, rather than after the lint.
        styleNotes()
        lintTask?.cancel()
        lintTask = Task {
            try? await Task.sleep(for: Self.lintDelay)
            guard !Task.isCancelled else { return }
            lintNow()
        }
    }

    /// Puts `*/` on the line below the caret when Return ends the line that opens a block note,
    /// with the caret directly beneath the opening `*`.
    /// The next `textDidChange` finds this text already observed, so it can't run twice.
    /// The note is colored here because replacing the text later would lose the caret.
    private func closeBlockNoteAfterReturn() {
        guard let opening = Notes.lineBreakOpeningBlockNote(from: observedText, to: plainText) else { return }
        let indent = String(repeating: " ", count: opening.asteriskColumn)
        var closed = text
        closed.insert(AttributedString(indent + "\n*/"), at: closed.characters.index(closed.startIndex, offsetBy: opening.lineBreak + 1))
        Self.greyNotes(in: &closed)
        text = closed
        let caret = text.characters.index(text.startIndex, offsetBy: opening.lineBreak + 1 + indent.count)
        selection = AttributedTextSelection(insertionPoint: caret)
    }

    /// Finishes the review marker at the caret with `keyword` and leaves the caret after it.
    /// The marker is colored here because replacing the text later would lose the caret.
    func completeMarker(with keyword: String) {
        guard let caret = caretOffset(),
              let marker = Notes.markerBeingCompleted(at: caret, in: plainText),
              let range = attributedRange(for: marker.range) else { return }
        let completion = Notes.markerText(for: keyword)
        var completed = text
        completed.replaceSubrange(range, with: AttributedString(completion))
        Self.greyNotes(in: &completed)
        text = completed
        let end = text.characters.index(text.startIndex, offsetBy: marker.range.lowerBound + completion.count)
        selection = AttributedTextSelection(insertionPoint: end)
    }

    /// Gives the entry `tableau` by writing its painting line, or takes the painting away
    /// when `tableau` is `nil`. It's an ordinary edit, kept or dropped by Save or Don't Save.
    func setTableau(_ tableau: Tableau?) {
        guard let edit = PaintingLine.edit(setting: tableau, in: plainText),
              let range = attributedRange(for: edit.range) else { return }
        text.replaceSubrange(range, with: AttributedString(edit.replacement))
        lintNow()
    }

    /// Lints right away if the text changed since the last lint, so play and English
    /// never act on a stale verdict. Returns whether it linted.
    @discardableResult
    private func lintIfStale() -> Bool {
        guard !isLintCurrent, linter != nil else { return false }
        lintTask?.cancel()
        lintNow()
        return true
    }

    /// Lints the current text immediately and restyles it.
    func lintNow() {
        lint(applied: nil)
    }

    /// Lints the current text, counts learner-typed fixes when requested, and restyles.
    /// `applied` is the issue whose fix Apply just inserted, which isn't the learner's own.
    ///
    /// Without a linter, as when the language pack fails to load, the writing is still
    /// kept for the next launch.
    private func lint(applied: Issue?, countsTypedFixes: Bool = true) {
        guard let linter else {
            persist(plainText)
            return
        }
        let plain = plainText
        // A question with choices has no single fix, so changing its words isn't fixing an error.
        let previousErrors = visibleIssues.filter {
            ($0.severity == .error || ($0.replacement == nil && $0.choices.isEmpty)) && $0 != applied
        }
        let previousText = lintedText
        observedText = plain
        issues = linter.lint(plain)
        lintedText = plain
        let wasRehearsal = isRehearsal
        if isRehearsal, !Self.holdsExample(plain) {
            isRehearsal = false
        }
        if !isRehearsal {
            // The errors before a rehearsal ended were the example's, so none of them count as fixed.
            // Stats see the French alone, so a note or Markdown symbol is never counted
            // as a sentence or logged as part of one.
            if !wasRehearsal && countsTypedFixes {
                for fix in typedFixes(of: previousErrors, from: previousText, to: plain) {
                    stats.recordFix(byLearner: true, issue: fix, in: Self.frenchOnly(previousText))
                }
            }
            stats.record(text: Self.frenchOnly(plain), issues: visibleIssues, editingAt: caretOffset())
        }
        persist(plain)
        applyStyling()
        refreshEnglish()
    }

    /// Errors from the previous lint that are gone because the learner typed the fix.
    ///
    /// An error counts only when its replacement now stands where the error was, so
    /// deleting a sentence never counts as fixing it.
    private func typedFixes(of errors: [Issue], from old: String, to new: String) -> [Issue] {
        guard old != new else { return [] }
        // Identical mistakes share a key, so compare counts: two "une fromage" before and
        // one after means one was fixed, whichever one now has its correction in place.
        var fixesLeft: [String: Int] = [:]
        for error in errors {
            fixesLeft[error.ignoreKey, default: 0] += 1
        }
        for issue in issues {
            fixesLeft[issue.ignoreKey]? -= 1
        }
        let shift = new.count - old.count
        return errors.filter { error in
            guard fixesLeft[error.ignoreKey, default: 0] > 0 else { return false }
            let isFixed: Bool
            if let replacement = error.replacement {
                // Edits elsewhere move the fix by at most the change in length.
                let start = max(0, error.offset + min(0, shift))
                let length = replacement.count + abs(shift)
                let window = String(new.dropFirst(start).prefix(length))
                isFixed = window.range(of: replacement, options: .caseInsensitive) != nil
            } else {
                isFixed = retypedWord(error, from: old, to: new)
            }
            if isFixed {
                fixesLeft[error.ignoreKey, default: 0] -= 1
            }
            return isFixed
        }
    }

    /// Whether the learner retyped a flagged word into one the linter now accepts.
    ///
    /// With no replacement to look for, the edit itself has to land on the word: the
    /// changed text must sit inside the old word and inside one new word that no issue
    /// flags. Deleting the word leaves no word around the edit, so it never counts.
    private func retypedWord(_ error: Issue, from old: String, to new: String) -> Bool {
        let old = Array(old), new = Array(new)
        let prefix = zip(old, new).prefix(while: { $0 == $1 }).count
        let suffix = zip(old.reversed(), new.reversed())
            .prefix(min(old.count, new.count) - prefix)
            .prefix(while: { $0 == $1 }).count
        let oldEdit = prefix..<(old.count - suffix)
        let newEdit = prefix..<(new.count - suffix)
        guard oldEdit.lowerBound >= error.range.lowerBound,
              oldEdit.upperBound <= error.range.upperBound else { return false }
        let word = FrenchTokenizer.tokens(in: String(new))
            .map { $0.offset..<($0.offset + $0.text.count) }
            .first { $0.lowerBound <= newEdit.lowerBound && newEdit.upperBound <= $0.upperBound }
        guard let word else { return false }
        return !issues.contains { $0.range.overlaps(word) }
    }

    /// Opens the card for the issue under the caret, if any.
    ///
    /// Moving the caret off an issue leaves the open card in place; typing, the close
    /// button, Apply and Ignore close it. The editor also resets its selection on its
    /// own when it isn't focused, which would otherwise close a card just opened.
    func selectionDidChange() {
        guard plainText == lintedText, let offset = caretOffset(),
              let hit = visibleIssues.first(where: { $0.range.contains(offset) || $0.range.upperBound == offset }),
              hit.id != selectedIssueID else { return }
        selectedIssueID = hit.id
        applyStyling()
    }

    /// Opens an issue's card and moves the caret to it.
    func select(_ issue: Issue) {
        guard plainText == lintedText, let range = attributedRange(for: issue.range) else { return }
        selectedIssueID = issue.id
        selection = AttributedTextSelection(insertionPoint: range.lowerBound)
        applyStyling()
    }

    /// Opens the card of the issue after or before the open one, wrapping around, as Xcode's
    /// Next Issue does; with no card open it starts from the caret.
    func selectAdjacentIssue(forward: Bool) {
        lintIfStale()
        let ordered = visibleIssues.sorted { $0.range.lowerBound < $1.range.lowerBound }
        guard !ordered.isEmpty else { return }
        let anchor = selectedIssue?.range.lowerBound ?? caretOffset() ?? 0
        let next = forward
            ? ordered.first { $0.range.lowerBound > anchor } ?? ordered.first
            : ordered.last { $0.range.lowerBound < anchor } ?? ordered.last
        if let next { select(next) }
    }

    /// Closes the open card.
    func closeCard() {
        selectedIssueID = nil
        applyStyling()
    }

    /// Replaces the issue's span with its fix, relints, and opens the next blocking issue.
    /// An issue with no replacement has nothing to apply.
    func apply(_ issue: Issue) {
        guard plainText == lintedText, let replacement = issue.replacement,
              let range = attributedRange(for: issue.range) else { return }
        let before = plainText
        text.replaceSubrange(range, with: AttributedString(replacement))
        if issue.severity == .error, !isRehearsal {
            stats.recordFix(byLearner: false, issue: issue, in: before)
        }
        lint(applied: issue)
        selectNext(after: issue.offset)
    }

    /// Answers a "did you mean" card. Keeping the learner's own wording hides the question
    /// wherever it appears; another choice replaces the words and relints.
    func choose(_ choice: Choice, for issue: Issue) {
        guard !issue.isOriginal(choice) else {
            ignore(issue)
            return
        }
        guard plainText == lintedText, let range = attributedRange(for: issue.range) else { return }
        text.replaceSubrange(range, with: AttributedString(choice.text))
        lint(applied: issue)
        selectNext(after: issue.offset)
    }

    /// Hides every occurrence of this issue, so a false positive never traps the learner.
    func ignore(_ issue: Issue) {
        ignoredKeys.insert(issue.ignoreKey)
        applyStyling()
        refreshEnglish()
        selectNext(after: issue.offset)
    }

    /// Opens the first blocking issue, used when the learner taps the locked play button on iPhone and iPad.
    func jumpToFirstError() {
        if let first = blockingIssues.first {
            select(first)
        }
    }

    /// A sample paragraph and its first sentence, which has no mistakes, so fixing the others
    /// never changes it. While the opening is in the text, the editor is still holding the example.
    struct Example {
        let text: String
        let opening: String
    }

    /// Five short paragraphs, each aimed at a different kind of mistake: noun gender, et and est,
    /// run-together words, capital letters, and look-alike words.
    static let examples: [Example] = [
        Example(
            text: "Ce matin, nous sommes allés à la boulangerie. Nous avons acheté un baguette et une gâteau. Le boulangère nous a aussi donné une pain au chocolat gratuit, et c'était délicieux!",
            opening: "Ce matin, nous sommes allés à la boulangerie."
        ),
        Example(
            text: "J'ai un petit chat qui s'appelle Biscuit. Mon chat et très curieux. Hier, il et monté sur la table et il à renversé mon verre d'eau. Maintenant, il est sous le canapé et il fait semblant de dormir.",
            opening: "J'ai un petit chat qui s'appelle Biscuit."
        ),
        Example(
            text: "Hier soir, nous avons regardé un film de fantômes. Jen'ai pas dormi de la nuit parceque j'entendais des bruits partout. Ce matin, mon frère m'a dit que c'était seulement le chat. Jene regarderai plus jamais de film d'horreur!",
            opening: "Hier soir, nous avons regardé un film de fantômes."
        ),
        Example(
            text: "Ma famille adore voyager. samedi, nous sommes allés à Paris pour visiter la tour Eiffel. Nous avons mangé des crêpes le Samedi soir et parlé Français avec un serveur très sympa.",
            opening: "Ma famille adore voyager."
        ),
        Example(
            text: "Mon voisin a un perroquet très drôle. Chaque matin, il répète la même question: Comment sava? Ilya toujours des enfants devant sa cage, et ils son très contents de l'écouter. Hier, c'était chaud, alors le perroquet est resté dehors.",
            opening: "Mon voisin a un perroquet très drôle."
        ),
    ]

    /// The example now on the page, so Try an example never repeats it twice in a row.
    private var currentExampleIndex: Int?

    /// The paragraph last loaded by Try an example.
    var currentExample: Example? {
        currentExampleIndex.map { Self.examples[$0] }
    }

    /// Whether `text` still holds the opening of any example.
    static func holdsExample(_ text: String) -> Bool {
        examples.contains { text.contains($0.opening) }
    }

    /// Starts the sample paragraph as unsaved writing from a clean slate, so a rehearsal
    /// never changes the next run: ignored issues come back, and playback and English reset.
    func loadExample(index: Int? = nil) {
        let choices = Self.examples.indices.filter { $0 != currentExampleIndex }
        let pick = index ?? choices.randomElement() ?? 0
        currentExampleIndex = pick
        show(.unsaved, text: Self.examples[pick].text, savedText: "")
        isRehearsal = true
        lintNow()
        jumpToFirstError()
    }

    /// Opens `contents` from a clean slate like the example, as the saved entry in `url`,
    /// or as unsaved writing without one.
    ///
    /// The old text's errors are dropped before the lint, so none of them count as
    /// fixed by the learner just because the new text happens to hold their fix.
    func open(_ contents: String, from url: URL? = nil) {
        show(url.map(EditorDocument.entry) ?? .unsaved, text: contents, savedText: url == nil ? "" : contents)
        lintNow()
    }

    /// Opens a saved entry, or throws when its file can't be read.
    func openEntry(_ url: URL) throws {
        open(try FrenchTextFile.text(at: url), from: url)
    }

    /// Starts today's journal entry, unsaved, with the day's prompt. Save names its file for `date`.
    func newEntry(on date: Date = .now) {
        newEntry(for: PromptCatalog.prompt(on: date), on: date)
    }

    /// Starts a prompt as an unsaved dated draft, with the caret where the answer goes.
    func newEntry(for prompt: WritingPrompt, on date: Date = .now) {
        startEntry(Self.guidedEntry(for: prompt, on: date), on: date)
    }

    /// Starts a confirmed Claude exercise, retaining its title and optional folded hint.
    func newEntry(for exercise: ExercisePrompt, on date: Date = .now) {
        startEntry(Self.guidedEntry(prompts: exercise.prompts, for: date), on: date)
        exerciseTitle = exercise.title
        exerciseHint = exercise.hint
        workspace?.setExerciseDetails(title: exercise.title, hint: exercise.hint)
    }

    /// Replaces the editor with a new unsaved entry and places its requested caret.
    private func startEntry(_ entry: (text: String, caret: Int), on date: Date) {
        show(.unsaved, text: entry.text, savedText: entry.text)
        entryDate = date
        let caret = text.characters.index(text.startIndex, offsetBy: entry.caret)
        selection = AttributedTextSelection(insertionPoint: caret)
        lintNow()
    }

    /// Starts over with a blank editor, as the Notebook's New does. Whatever wasn't
    /// saved is let go, since the learner already chose Save or Don't Save.
    func startNew() {
        show(.unsaved, text: "", savedText: "")
        entryDate = .now
        lintNow()
    }

    // MARK: - Saving

    /// Saves the writing. A saved entry is written back to its file; unsaved writing
    /// becomes a new entry named for its date and `title`.
    ///
    /// - Throws: `Journal.FileChangedElsewhere` when the entry's file was changed in
    ///   another app since it was opened or last saved. Nothing is written, and the
    ///   writing stays in the editor and its kept draft.
    func save(title: String? = nil) throws {
        guard let journal, canSave else { return }
        let plain = plainText
        if let fileURL {
            try journal.write(plain, to: fileURL, replacing: savedText)
            didSave(plain, as: fileURL)
        } else {
            try saveAsNewEntry(title: title)
        }
    }

    /// Saves over the entry's file even though it was changed in another app: the
    /// learner's Replace answer to a save conflict.
    func saveReplacingFile() throws {
        guard let journal, canSave, let fileURL else { return }
        let plain = plainText
        try journal.write(plain, to: fileURL)
        didSave(plain, as: fileURL)
    }

    /// Opens the entry's file as it now is, letting the editor's changes go: the learner's
    /// Reload answer to a save conflict.
    func reloadFromFile() throws {
        guard let fileURL else { return }
        try openEntry(fileURL)
    }

    /// Saves the writing as a new entry named for its date and `title`, leaving any entry
    /// it came from as it was saved.
    func saveAsNewEntry(title: String?) throws {
        guard let journal, canSave else { return }
        let plain = plainText
        let url = try journal.createEntry(text: plain, title: title, on: document == .unsaved ? entryDate : .now)
        didSave(plain, as: url)
    }

    /// The name Save would give new writing, such as "2026-10-31 Une journée au marché".
    func proposedName(title: String?) -> String {
        journal?.proposedName(title: title, on: document == .unsaved ? entryDate : .now) ?? ""
    }

    /// Notes that the editor now shows the saved entry at `url`.
    private func didSave(_ plain: String, as url: URL) {
        document = .entry(url)
        savedText = plain
        bufferedText = plain
        cannotKeepDraft = false
        // Clearing disowns the old writing even if its file stays, so it's never restored.
        try? workspace?.clearUnsaved()
        workspace?.setOpenDocument(document)
    }

    // MARK: - Managing entries

    /// Gives a saved entry a new title; the open entry follows its file.
    func renameEntry(_ url: URL, to title: String) throws {
        guard let journal else { return }
        let renamed = try journal.rename(url, to: title)
        if url == fileURL {
            document = .entry(renamed)
            workspace?.setOpenDocument(document)
            // The kept draft still names the old file, so keep it again under the new one,
            // or the next launch wouldn't match it to this entry and the changes would be lost.
            bufferedText = nil
            persist(plainText)
        }
    }

    /// Copies a saved entry, leaving the editor as it is.
    @discardableResult
    func duplicateEntry(_ url: URL) throws -> URL? {
        try journal?.duplicate(url)
    }

    /// Deletes a saved entry. The learner has already confirmed the delete, so deleting
    /// the open one clears the editor too, and moving on asks nothing about "Untitled".
    func deleteEntry(_ url: URL) throws {
        try journal?.delete(url)
        guard url == fileURL else { return }
        startNew()
    }

    /// Keeps any typing the last lint hasn't kept yet, as when the app goes to the background.
    func saveNow() {
        persist(plainText)
    }

    /// Replaces the editor's writing with `contents` as `newDocument`. Whatever wasn't
    /// saved is let go, since the learner already chose Save or Don't Save.
    private func show(_ newDocument: EditorDocument, text contents: String, savedText saved: String) {
        // Clearing disowns the old writing even if its file stays, so it's never restored.
        try? workspace?.clearUnsaved()
        cannotKeepDraft = false
        replaceText(with: contents)
        document = newDocument
        savedText = saved
        exerciseTitle = nil
        exerciseHint = nil
        workspace?.clearExerciseDetails()
        bufferedText = nil
        workspace?.setOpenDocument(newDocument)
    }

    /// The French month names, as a journal writes them.
    private static let frenchMonths = [
        "janvier", "février", "mars", "avril", "mai", "juin",
        "juillet", "août", "septembre", "octobre", "novembre", "décembre"
    ]

    /// The note above a new entry's date, which also shows the learner that notes exist.
    static let entryGuide = "// Write in French, then keep going. Grey notes are never checked."

    /// Builds one prompt's note and answer line, with the caret after its French starter, if any.
    static func guidedEntry(for prompt: WritingPrompt, on date: Date) -> (text: String, caret: Int) {
        let entry = guidedEntry(prompts: [prompt.text], for: date)
        let starter = prompt.starter ?? ""
        return (entry.text + starter, entry.caret + starter.count)
    }

    /// Builds English guidance notes and blank answer lines, with the caret directly
    /// beneath the first note, on its answer line.
    static func guidedEntry(prompts: [String], for date: Date) -> (text: String, caret: Int) {
        let opening = dateHeading(for: date)
        let blocks = prompts.map { "\n// \($0)\n" }
        guard let first = blocks.first else { return (opening, opening.count) }
        // Nothing follows the last note's answer line, so a single prompt ends right where the caret goes.
        return (opening + blocks.joined(separator: "\n"), opening.count + first.count)
    }

    /// The unchecked guide and French date shared by every new entry.
    ///
    /// The date line has no full stop, so it never counts as a checked sentence on its
    /// own, and the first of the month is written "1er", as French dates are.
    private static func dateHeading(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        let weekday = Journal.frenchWeekdays[min(max((parts.weekday ?? 1) - 1, 0), 6)]
        let day = parts.day == 1 ? "1er" : "\(parts.day ?? 1)"
        let month = frenchMonths[min(max((parts.month ?? 1) - 1, 0), 11)]
        return entryGuide + "\n\(weekday) \(day) \(month) \(parts.year ?? 2026)\n"
    }

    /// Drops the old text and everything about it: its errors, ignored issues, the card,
    /// playback and English, so nothing carries over into the new text.
    private func replaceText(with contents: String) {
        narrator.stop()
        phraseNarrator.stop()
        lintTask?.cancel()
        translationTask?.cancel()
        ignoredKeys = []
        issues = []
        selectedIssueID = nil
        english = .idle
        isRehearsal = false
        text = AttributedString(contents)
        selection = AttributedTextSelection()
    }

    // MARK: - Play

    /// Stops the French and goes back to the start, as Xcode's Stop button does.
    func stopPlaying() {
        narrator.stop()
    }

    /// Uses one system voice for French and phrasebook playback, stopping any old voice.
    func setPlaybackVoice(_ voiceID: String) {
        narrator.stop()
        phraseNarrator.stop()
        speakingPhraseID = nil
        narrator.voiceID = voiceID
        phraseNarrator.voiceID = voiceID
    }

    /// Pauses, resumes, or starts the French; any edit to the text stops playback.
    func togglePlay() {
        phraseNarrator.stop()
        lintIfStale()
        switch narrator.state {
        case .speaking:
            narrator.pause()
        case .paused:
            narrator.resume()
        case .idle:
            // The notes are spaces here, so only the French is read aloud, and the
            // spoken word's offsets still match the editor.
            guard isLintCurrent, !isLocked, hasFrench else { return }
            narrator.speak(frenchText)
        }
    }

    // MARK: - Phrasebook

    /// Whether this phrase is being read aloud right now.
    func isSpeaking(_ phrase: Phrase) -> Bool {
        speakingPhraseID == phrase.id && phraseNarrator.isSpeaking
    }

    /// Reads a phrase aloud, stopping the French first, or stops it if it's already playing.
    func togglePhrase(_ phrase: Phrase) {
        if isSpeaking(phrase) {
            phraseNarrator.stop()
            return
        }
        narrator.stop()
        speakingPhraseID = phrase.id
        phraseNarrator.speak(phrase.french)
    }

    /// Stops a phrase that's playing, as when the phrasebook closes.
    func stopPhrase() {
        phraseNarrator.stop()
    }

    // MARK: - English

    /// Translates the text when English is on and the French is correct.
    private func refreshEnglish() {
        translationTask?.cancel()
        guard isEnglishOn, !isLocked, hasFrench, let translator else {
            english = .idle
            return
        }
        let current = plainText
        // Each line goes to the translator without its layout Markdown, which comes back on
        // the matching English line. Emphasis on a few words goes along with them.
        let lines = Notes.removed(current)
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { Markdown.line(String($0)) }
        let source = lines.map(Markdown.translatable).joined(separator: "\n")
        english = .translating
        translationTask = Task {
            do {
                // Quoted text is skipped by the checker and kept as written in the English too.
                let raw = try await translator.translate(source)
                let translated = Quotes.restoringQuoted(from: source, in: raw)
                // A line whose emphasis didn't survive translation gets its emphasized words
                // translated on their own, to find them again in the English.
                var spanTranslations: [[String]] = Array(repeating: [], count: lines.count)
                for index in Markdown.linesMissingEmphasis(in: translated, like: lines) {
                    for phrase in Markdown.phrases(in: lines[index]) {
                        spanTranslations[index].append((try? await translator.translate(phrase)) ?? "")
                    }
                }
                guard !Task.isCancelled, current == plainText else { return }
                english = .translated(Markdown.restyled(translated, like: lines, spanTranslations: spanTranslations))
                englishSource = current
            } catch TranslationUnavailable.notInstalled {
                guard !Task.isCancelled else { return }
                english = .unavailable("To see English, download the English translation in Coquille's Settings.")
            } catch TranslationUnavailable.unsupported {
                guard !Task.isCancelled else { return }
                english = .unavailable("On-device translation from French isn't available on this device.")
            } catch {
                guard !Task.isCancelled else { return }
                english = .unavailable("The translation couldn't be made: \(error.localizedDescription)")
            }
        }
    }

    /// Tries the English again when it was unavailable, as after the language pack is installed.
    func recheckEnglish() {
        if case .unavailable = english { refreshEnglish() }
    }

    // MARK: - Styling

    /// Restyles the text when the narrator moves to a new word.
    func spokenWordDidChange() {
        applyStyling()
    }

    /// The word being read aloud, as character offsets into the text, or `nil`.
    private var spokenWordRange: Range<Int>? {
        guard narrator.state != .idle, let utf16 = narrator.spokenRange else { return nil }
        // The narrator reads `frenchText`, so its UTF-16 offsets are measured there.
        let spoken = frenchText
        guard let range = Range(NSRange(location: utf16.lowerBound, length: utf16.count), in: spoken) else { return nil }
        let lower = spoken.distance(from: spoken.startIndex, to: range.lowerBound)
        return lower..<(lower + spoken[range].count)
    }

    /// Greys the notes and Markdown symbols, and only those, right away, leaving the
    /// issue styling for the next lint.
    ///
    /// It runs on every edit because typed text takes on the color of the text before
    /// it: without it, a line typed after a note would stay grey until the lint.
    private func styleNotes() {
        var styled = text
        Self.greyNotes(in: &styled)
        if styled != text {
            text = styled
        }
    }

    /// Clears every text color in `styled`, then colors each note and Markdown symbol the
    /// secondary grey and each review marker the brand color. A painting line that shows
    /// no painting, from an unknown title or after the first, stays grey like a note.
    private static func greyNotes(in styled: inout AttributedString) {
        styled.foregroundColor = nil
        let plain = String(styled.characters)
        let markers = Set(Notes.markerRanges(in: plain)).subtracting(PaintingLine.inactiveRanges(in: plain))
        for note in Notes.ranges(in: plain) {
            color(note, markers.contains(note) ? markerColor : noteColor, in: &styled)
        }
        for symbol in Markdown.ranges(in: plain) {
            color(symbol, noteColor, in: &styled)
        }
    }

    /// Colors the characters at `range` in `styled`.
    private static func color(_ range: Range<Int>, _ color: Color, in styled: inout AttributedString) {
        let characters = styled.characters
        guard range.upperBound <= characters.count else { return }
        let lower = characters.index(characters.startIndex, offsetBy: range.lowerBound)
        let upper = characters.index(lower, offsetBy: range.count)
        styled[lower..<upper].foregroundColor = color
    }

    /// The grey of a note: darker than the placeholder's, since the learner reads notes again.
    private static let noteColor = Color.secondary

    /// The color of a review marker, set apart from the grey notes as Xcode sets apart a MARK.
    private static let markerColor = Color.brand

    /// Greys the notes, underlines each visible issue by severity, highlights the open
    /// one, and highlights the word being read aloud.
    private func applyStyling() {
        guard plainText == lintedText else { return }
        var styled = text
        styled.underlineStyle = nil
        styled.backgroundColor = nil
        Self.greyNotes(in: &styled)
        for issue in visibleIssues {
            guard let range = attributedRange(for: issue.range, in: styled) else { continue }
            styled[range].underlineStyle = Self.underline(for: issue.severity)
            if issue.id == selectedIssueID {
                styled[range].backgroundColor = Self.highlight(for: issue.severity)
            }
        }
        if let spoken = spokenWordRange, let range = attributedRange(for: spoken, in: styled) {
            styled[range].backgroundColor = Self.spokenHighlight
        }
        if styled != text {
            text = styled
        }
    }

    /// Red solid for errors, orange dots for warnings, muted dashes for suggestions.
    private static func underline(for severity: Severity) -> Text.LineStyle {
        switch severity {
        case .error: Text.LineStyle(pattern: .solid, color: .red)
        case .warning: Text.LineStyle(pattern: .dot, color: .orange)
        case .suggestion: Text.LineStyle(pattern: .dash, color: .secondary)
        }
    }

    /// The tint behind the word being read aloud.
    private static let spokenHighlight = Color.brand.opacity(0.22)

    /// A soft tint behind the open issue, in its severity's color.
    private static func highlight(for severity: Severity) -> Color {
        switch severity {
        case .error: .red.opacity(0.14)
        case .warning: .orange.opacity(0.16)
        case .suggestion: .gray.opacity(0.16)
        }
    }

    // MARK: - Workspace

    /// Puts back the writing from last time, into an empty editor only: unsaved writing,
    /// or an entry with any changes it hadn't saved.
    /// A restored example is still the example, so its mistakes still aren't the learner's.
    func restore() {
        guard let workspace, let journal, !hasText else { return }
        var restored = workspace.openDocument(in: journal)
        var saved = ""
        let draft = workspace.unsavedDraft()
        var contents = draft?.text ?? ""
        // The open entry was removed outside the app, as from Finder: its writing comes
        // back as unsaved writing named for today, as deleting it in the app leaves it.
        let recovered = restored == .unsaved && workspace.openedAnEntry
        if recovered {
            do {
                try workspace.recoverUnsaved(draft?.text)
            } catch {
                cannotKeepDraft = true
            }
        }
        if case .entry(let url) = restored {
            if let file = try? FrenchTextFile.text(at: url) {
                // The draft's changes were made against the entry as it was then, so that
                // stays the baseline: if another app changed the file since, Save raises
                // the save conflict instead of writing over it.
                if let draft, draft.text != file, let baseline = draft.savedText {
                    saved = baseline
                } else {
                    saved = file
                }
                contents = draft?.text ?? file
            } else {
                restored = .unsaved
            }
        }
        // A guided entry begun before midnight keeps the day it was begun, and the
        // prompt it started with, so an untouched prompt still isn't an edit.
        if restored == .unsaved, !recovered {
            if let date = draft?.entryDate { entryDate = date }
            saved = draft?.savedText ?? ""
        }
        document = restored
        savedText = saved
        bufferedText = contents
        observedText = contents
        isRehearsal = restored == .unsaved && Self.holdsExample(contents)
        if restored == .unsaved, !contents.isEmpty, let details = workspace.exerciseDetails() {
            exerciseTitle = details.title
            exerciseHint = details.hint
        }
        text = AttributedString(contents)
    }

    /// Keeps the writing between launches, as the Notebook keeps its editor: unsaved
    /// writing as it stands, or an entry's changes until they're saved or discarded.
    /// Nothing here touches the journal.
    ///
    /// `bufferedText` only moves on once the writing is kept, so a failed write is tried
    /// again on the next call rather than skipped as unchanged.
    private func persist(_ plain: String) {
        guard plain != bufferedText, let workspace else { return }
        if document == .unsaved || isEdited {
            do {
                try workspace.writeUnsaved(plain, for: document, entryDate: entryDate, savedText: savedText)
            } catch {
                cannotKeepDraft = true
                return
            }
        } else {
            // Clearing disowns the old writing even if its file stays, so it's never restored.
            try? workspace.clearUnsaved()
        }
        bufferedText = plain
        cannotKeepDraft = false
    }

    /// Whether `text` would still block play: an error the linter finds in it, or `nil`
    /// before the French pack has loaded. Used to mark entries in the journal list.
    func hasErrors(in text: String) -> Bool? {
        guard let linter else { return nil }
        return linter.lint(text).contains { $0.severity.blocksPlayback }
    }

    // MARK: - Helpers

    /// Opens the next blocking issue after `offset`, wrapping to the first, or closes the card.
    private func selectNext(after offset: Int) {
        let candidates = blockingIssues.isEmpty ? visibleIssues : blockingIssues
        if let next = candidates.first(where: { $0.offset > offset }) ?? candidates.first {
            select(next)
        } else {
            closeCard()
        }
    }

    /// The caret's character offset, or the start of the selection.
    private func caretOffset() -> Int? {
        let index: AttributedString.Index
        switch selection.indices(in: text) {
        case .insertionPoint(let point):
            index = point
        case .ranges(let ranges):
            guard let first = ranges.ranges.first else { return nil }
            index = first.lowerBound
        }
        return text.characters.distance(from: text.startIndex, to: index)
    }

    /// Converts character offsets to a range in the current text.
    private func attributedRange(for range: Range<Int>) -> Range<AttributedString.Index>? {
        attributedRange(for: range, in: text)
    }

    /// Converts character offsets to a range in `string`, or `nil` if out of bounds.
    private func attributedRange(for range: Range<Int>, in string: AttributedString) -> Range<AttributedString.Index>? {
        let characters = string.characters
        guard range.lowerBound >= 0, range.upperBound <= characters.count else { return nil }
        let lower = characters.index(characters.startIndex, offsetBy: range.lowerBound)
        let upper = characters.index(lower, offsetBy: range.count)
        return lower..<upper
    }
}
