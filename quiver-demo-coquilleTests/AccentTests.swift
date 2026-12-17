// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import XCTest
@testable import quiver_demo_coquille

/// Covers the accent check: a word Lexique doesn't know, but knows with other accents,
/// cedillas or diaereses, whether or not the system spellchecker reports it.
///
/// Missing, extra and wrong accents are all caught, and a mark French never writes, such
/// as the acute on á, is named. Two real words told apart only by their accent, such as
/// ou and où, are left to later contextual rules.
@MainActor
final class AccentTests: XCTestCase {

    /// Reports nothing, as when the system spellchecker passes a word over.
    private struct SilentSpellChecker: SpellChecker {
        func misspellings(in text: String) -> [Misspelling] { [] }
    }

    /// Reports a fixed list of misspellings.
    private struct FakeSpellChecker: SpellChecker {
        let results: [Misspelling]
        func misspellings(in text: String) -> [Misspelling] { results }
    }

    private func linter(_ spellChecker: any SpellChecker = SilentSpellChecker()) throws -> Linter {
        let pack = try LanguagePack.french()
        return Linter(spellChecker: spellChecker, grammar: pack.grammar, lexicon: pack.lexicon, explanations: pack.explanations)
    }

    /// The accent issues in `text`.
    private func accentIssues(in text: String, using spellChecker: any SpellChecker = SilentSpellChecker()) throws -> [Issue] {
        try linter(spellChecker).lint(text).filter { $0.kind == .accent }
    }

    // MARK: - Accents French never writes

    // A lone á, which the system spellchecker lets through, is the preposition à.
    func testAcuteOnAIsTheGraveAccent() throws {
        let issue = try XCTUnwrap(accentIssues(in: "J'ai conduit mon fils á l'école.").first)
        XCTAssertEqual(issue.original, "á")
        XCTAssertEqual(issue.replacement, "à")
        XCTAssertEqual(issue.severity, .error)
        XCTAssertEqual(issue.reason, "French never writes á. Here it's à.")
        XCTAssertFalse(issue.hint.contains("à"), "The hint names the mistake, not the fix")
    }

    // Where only the verb avoir fits, as after il, á is a with no accent.
    func testAcuteOnAAfterASubjectIsAvoir() throws {
        XCTAssertEqual(try accentIssues(in: "Il á faim.").first?.replacement, "a")
        XCTAssertEqual(try accentIssues(in: "Il y á un chat.").first?.replacement, "a")
    }

    // A comma ends the clause: qui before it says nothing about á after it (Codex audit, Dec 17).
    func testCommaBreaksTheAvoirContext() throws {
        let issue = try XCTUnwrap(accentIssues(in: "Qui, á ton avis, va gagner ?").first)
        XCTAssertEqual(issue.replacement, "à")
        XCTAssertEqual(issue.severity, .error)
    }

    // After ça, a place or a name next means à; either way it stays a warning (Codex audit, Dec 17).
    func testAAfterCaBeforeAPlaceIsTheProposition() throws {
        let issue = try XCTUnwrap(accentIssues(in: "Fais ça á Paris.").first)
        XCTAssertEqual(issue.replacement, "à")
        XCTAssertEqual(issue.severity, .warning)
        XCTAssertEqual(OrthographicFilter.likeliestSpelling(of: "á", among: ["a", "à"], after: "ça", beforeName: true), "à")
        XCTAssertEqual(OrthographicFilter.likeliestSpelling(of: "á", among: ["a", "à"], after: "ça"), "a")
    }

    // A system guess that isn't an accent fix can't turn the a/à warning into an error.
    func testOtherGuessCantMakeAmbiguousAnError() throws {
        let checker = FakeSpellChecker(results: [Misspelling(offset: 8, word: "á", guesses: ["as", "à", "a"])])
        let issues = try linter(checker).lint("Fais ça á Paris.")
        XCTAssertTrue(issues.allSatisfy { $0.severity != .error }, "\(issues.map(\.original))")
    }

    // Télétravailler comes from Tools/fr.verb-overrides.json, so its forms aren't spelling
    // mistakes (Codex B2 audit, Dec 17).
    func testTeletravaillerIsKnown() throws {
        let checker = FakeSpellChecker(results: [Misspelling(offset: 3, word: "télétravaille", guesses: ["télétravail"])])
        XCTAssertTrue(try linter(checker).lint("Je télétravaille depuis trois ans.").isEmpty)
        let pack = try LanguagePack.french()
        XCTAssertTrue(pack.lexicon.contains("télétravaillons"))
        XCTAssertTrue(pack.lexicon.contains("télétravaillé"))
    }

    // After qui, a and à could both be meant, so the fix is a warning that never blocks.
    func testAmbiguousAAfterQuiIsAWarning() throws {
        let issue = try XCTUnwrap(accentIssues(in: "C'est lui qui á gagné.").first)
        XCTAssertEqual(issue.replacement, "a")
        XCTAssertEqual(issue.severity, .warning)
    }

    // An acute on o, i or u is never French either.
    func testOtherForeignAccents() throws {
        let issue = try XCTUnwrap(accentIssues(in: "Il est trés grand et trés fórt.").last)
        XCTAssertEqual(issue.original, "fórt")
        XCTAssertEqual(issue.replacement, "fort")
        XCTAssertEqual(issue.reason, "French never writes ó. Here it's fort.")
    }

    // MARK: - Missing, extra and wrong accents

    // A missing accent the system spellchecker passes over is a warning with its fix.
    func testMissingAccent() throws {
        let issue = try XCTUnwrap(accentIssues(in: "Mon frere est grand.").first)
        XCTAssertEqual(issue.replacement, "frère")
        XCTAssertEqual(issue.severity, .warning)
        XCTAssertEqual(issue.hint, "frere is missing an accent. Look again at its letters.")
        XCTAssertEqual(issue.reason, "frere needs its accent: frère.")
    }

    // An accent leaning the wrong way: the acute on trés is the grave of très.
    func testWrongAccentType() throws {
        let issue = try XCTUnwrap(accentIssues(in: "Il est trés grand.").first)
        XCTAssertEqual(issue.replacement, "très")
        XCTAssertEqual(issue.reason, "trés has the wrong accent: it's très.")
    }

    // A second accent still missing is a missing accent; an accent on the wrong letter,
    // as in meré for mère, counts as a wrong accent.
    func testMisplacedAccent() throws {
        let issue = try XCTUnwrap(accentIssues(in: "Le teléphone sonne.").first)
        XCTAssertEqual(issue.replacement, "téléphone")
        XCTAssertEqual(OrthographicFilter.accentMistake(from: "teléphone", to: "téléphone"), .accentMissing)
        XCTAssertEqual(OrthographicFilter.accentMistake(from: "meré", to: "mère"), .accentWrong)
    }

    // An accent the word doesn't take, at the start of a sentence, keeps its capital.
    func testExtraAccent() throws {
        let issue = try XCTUnwrap(accentIssues(in: "Mérci beaucoup.").first)
        XCTAssertEqual(issue.replacement, "Merci")
        XCTAssertEqual(issue.reason, "Mérci takes no accent here: Merci.")
    }

    // A missing cedilla and a missing capital accent are accent slips too.
    func testCedillaAndCapital() throws {
        XCTAssertEqual(try accentIssues(in: "Le garcon joue.").first?.replacement, "garçon")
        XCTAssertEqual(try accentIssues(in: "Ecole fermée aujourd'hui.").first?.replacement, "École")
    }

    // The learner's own accents decide between spellings: éléve is élève, not élevé,
    // and meme is même, not mémé.
    func testTheLearnersAccentsPickTheSpelling() {
        XCTAssertEqual(OrthographicFilter.likeliestSpelling(of: "éléve", among: ["élevé", "élève"], after: nil), "élève")
        XCTAssertEqual(OrthographicFilter.likeliestSpelling(of: "meme", among: ["mémé", "même"], after: nil), "même")
        XCTAssertNil(OrthographicFilter.likeliestSpelling(of: "tete", among: ["tète", "tété", "tête"], after: nil))
    }

    // The kinds of slip, as the hint words them.
    func testAccentMistakeKinds() {
        XCTAssertEqual(OrthographicFilter.accentMistake(from: "ecole", to: "école"), .accentMissing)
        XCTAssertEqual(OrthographicFilter.accentMistake(from: "mérci", to: "merci"), .accentExtra)
        XCTAssertEqual(OrthographicFilter.accentMistake(from: "trés", to: "très"), .accentWrong)
        XCTAssertEqual(OrthographicFilter.accentMistake(from: "tète", to: "tête"), .accentWrong)
    }

    // MARK: - With the system spellchecker

    // A tie Lexique can't settle, as tête, tète and tété for "tete", takes the system's best guess.
    func testReportedTieTakesTheSystemGuess() throws {
        let checker = FakeSpellChecker(results: [Misspelling(offset: 3, word: "tete", guesses: ["tête", "tète", "tee"])])
        let issue = try XCTUnwrap(accentIssues(in: "Ma tete.", using: checker).first)
        XCTAssertEqual(issue.replacement, "tête")
        XCTAssertEqual(issue.severity, .error)
    }

    // A word the system reports with no French guess still gets its accent fix from Lexique.
    func testReportedWordWithoutGuessesGetsTheLexiconFix() throws {
        let checker = FakeSpellChecker(results: [Misspelling(offset: 3, word: "pére", guesses: [])])
        let issue = try XCTUnwrap(accentIssues(in: "Mon pére arrive.", using: checker).first)
        XCTAssertEqual(issue.replacement, "père")
        XCTAssertEqual(issue.severity, .error)
    }

    // An elided word keeps its article in the fix.
    func testElidedWord() throws {
        let checker = FakeSpellChecker(results: [Misspelling(offset: 4, word: "l'ecole", guesses: ["l'école"])])
        XCTAssertEqual(try accentIssues(in: "Va à l'ecole.", using: checker).first?.replacement, "l'école")
        XCTAssertEqual(try accentIssues(in: "Va à l'ecole.").first?.replacement, "école")
    }

    // MARK: - Left alone

    // An unreported word with several spellings and no clear one is left to the system spellchecker.
    func testUnreportedTieStaysSilent() throws {
        XCTAssertTrue(try accentIssues(in: "Ma tete.").isEmpty)
    }

    // A capital in mid-sentence marks a name, as in Rene, which isn't a slip for René.
    func testNamesInMidSentenceAreLeftAlone() throws {
        XCTAssertTrue(try accentIssues(in: "Hier, j'ai vu Rene au marché.").isEmpty)
    }

    // Correct French, typed with composed or decomposed accents, raises nothing.
    func testCorrectFrenchStaysSilent() throws {
        XCTAssertTrue(try accentIssues(in: "Le garçon est à l'école. Il est très content, même déçu.").isEmpty)
        XCTAssertTrue(try accentIssues(in: "Mon fre\u{300}re va a\u{300} l'e\u{301}cole.").isEmpty)
    }

    // Notes are never checked.
    func testNotesAreLeftAlone() throws {
        XCTAssertTrue(try accentIssues(in: "// á trés ecole\nBonjour.").isEmpty)
    }

    // Two real words told apart only by their accent need the words around them, so the
    // accent check leaves them for now: ou here should be où.
    func testHomographsAreNotYetChecked() throws {
        XCTAssertTrue(try accentIssues(in: "Je ne sais pas ou il est.").isEmpty)
    }
}
