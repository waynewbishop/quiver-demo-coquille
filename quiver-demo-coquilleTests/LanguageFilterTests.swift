// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import XCTest
@testable import quiver_demo_coquille

/// Covers the English check: a sentence of three or more words that Apple's recognizer is
/// sure is English becomes one error, which keeps play and the English pane locked.
@MainActor
final class LanguageFilterTests: XCTestCase {

    /// Reports nothing, as the Mac's French spellchecker does for plain English.
    private struct SilentSpellChecker: SpellChecker {
        func misspellings(in text: String) -> [Misspelling] { [] }
    }

    /// The full pipeline over the bundled pack, with a spellchecker that lets English through.
    private func linter() throws -> Linter {
        let pack = try LanguagePack.french()
        return Linter(
            spellChecker: SilentSpellChecker(),
            grammar: pack.grammar,
            lexicon: pack.lexicon,
            explanations: pack.explanations
        )
    }

    /// The English-check issues the full pipeline raises for `text`.
    private func notFrench(in text: String) throws -> [Issue] {
        try linter().lint(text).filter { $0.kind == .notFrench }
    }

    // MARK: - English is caught

    // Karen's sentence: every word passes the spellchecker, and "car" and "drive" are in Lexique.
    func testKarensSentenceIsCaught() throws {
        let issues = try notFrench(in: "I can drive my car")
        XCTAssertEqual(issues.count, 1)
        XCTAssertEqual(issues.first?.original, "I can drive my car")
        XCTAssertEqual(issues.first?.severity, .error)
    }

    // An English sentence is one issue, and nothing else is reported inside it.
    func testEnglishSentenceIsTheOnlyIssue() throws {
        let issues = try linter().lint("I can drive my car")
        XCTAssertEqual(issues.map(\.kind), [.notFrench])
    }

    // The issue blocks play and the English pane, like any other error.
    func testEnglishBlocksPlayback() throws {
        let issue = try XCTUnwrap(notFrench(in: "I can drive my car").first)
        XCTAssertTrue(issue.severity.blocksPlayback)
        XCTAssertNil(issue.replacement)
    }

    // Everyday English sentences of different shapes are all caught.
    func testEverydayEnglishIsCaught() throws {
        let sentences = [
            "I went to the store today.",
            "My son plays basketball on Saturdays.",
            "The weather is nice in Seattle.",
            "We are going to the mountains next summer.",
            "Where is the train station?",
            "I would like a cup of tea, please.",
            "Yesterday I ran five kilometres at parkrun.",
        ]
        for sentence in sentences {
            XCTAssertEqual(try notFrench(in: sentence).count, 1, sentence)
        }
    }

    // English without a final full stop or capital is still caught.
    func testLowercaseEnglishWithoutPunctuationIsCaught() throws {
        XCTAssertEqual(try notFrench(in: "i like to drink tea every morning").count, 1)
    }

    // In a paragraph, each English sentence is flagged on its own.
    func testEachEnglishSentenceIsFlagged() throws {
        let text = "I can drive my car. My wife likes the mountains. We live near Seattle."
        XCTAssertEqual(try notFrench(in: text).count, 3)
    }

    // The issue covers the words of the sentence, not the space after it.
    func testIssueSpansTheSentenceWords() throws {
        let text = "J'aime le thé. I can drive my car. Il fait beau."
        let issue = try XCTUnwrap(notFrench(in: text).first)
        XCTAssertEqual(issue.original, "I can drive my car")
        let start = text.index(text.startIndex, offsetBy: issue.offset)
        XCTAssertTrue(text[start...].hasPrefix("I can drive my car"))
    }

    // MARK: - French is left alone

    // Ordinary French sentences raise no English issue.
    func testFrenchIsNotFlagged() throws {
        let sentences = [
            "Je peux conduire ma voiture.",
            "J'aime le thé.",
            "Mon fils joue au basket.",
            "Hier, je suis allé au parc avec mon fils.",
            "Nous allons à Chamonix l'été prochain.",
            "Il fait beau aujourd'hui.",
            "Ma femme et moi, nous habitons près de Seattle.",
            "Je bois du thé tous les matins.",
        ]
        for sentence in sentences {
            XCTAssertTrue(try notFrench(in: sentence).isEmpty, sentence)
        }
    }

    // French with English names and borrowed words is still French.
    func testFrenchWithEnglishNamesIsNotFlagged() throws {
        let sentences = [
            "Je vais chez Trader Joe's ce soir.",
            "Le samedi, je fais le parkrun avec mes amis.",
            "Le weekend, je fais du jogging.",
            "J'écris dans Coquille sur mon iPhone.",
        ]
        for sentence in sentences {
            XCTAssertTrue(try notFrench(in: sentence).isEmpty, sentence)
        }
    }

    // French with mistakes is French: the other rules handle it.
    func testFrenchWithMistakesIsNotFlagged() throws {
        XCTAssertTrue(try notFrench(in: "Je suis allé au magasin hier et j'ai acheter du pain.").isEmpty)
        XCTAssertTrue(try notFrench(in: "Elle est tres gentil.").isEmpty)
    }

    // In a mixed paragraph, only the English sentence is flagged.
    func testOnlyTheEnglishSentenceInAMixIsFlagged() throws {
        let text = "J'aime le thé. I went to the store today. Il fait beau à Seattle."
        let issues = try notFrench(in: text)
        XCTAssertEqual(issues.map(\.original), ["I went to the store today"])
    }

    // MARK: - By length

    // Two words are too few to judge; three, four and five words are caught.
    func testEnglishByLength() throws {
        XCTAssertTrue(try notFrench(in: "Drive carefully.").isEmpty, "2 words")
        XCTAssertEqual(try notFrench(in: "I drink tea.").count, 1, "3 words")
        XCTAssertEqual(try notFrench(in: "I drink hot tea.").count, 1, "4 words")
        XCTAssertEqual(try notFrench(in: "I can drive my car.").count, 1, "5 words")
    }

    // The same lengths in French all pass.
    func testFrenchByLength() throws {
        for sentence in ["Bonne journée.", "Je bois du thé.", "Je bois du thé chaud.", "Je peux conduire ma voiture."] {
            XCTAssertTrue(try notFrench(in: sentence).isEmpty, sentence)
        }
    }

    // Two English sentences together are two issues, one per sentence.
    func testTwoEnglishSentences() throws {
        let issues = try notFrench(in: "I can drive my car. We are going to the mountains next summer.")
        XCTAssertEqual(issues.map(\.original), ["I can drive my car", "We are going to the mountains next summer"])
    }

    // Two English sentences on separate lines are caught too.
    func testTwoEnglishSentencesOnTwoLines() throws {
        XCTAssertEqual(try notFrench(in: "I drink tea every morning.\nMy son plays basketball.").count, 2)
    }

    // MARK: - Other languages

    // Spanish whose every word is also French is still caught: "Cal is his name".
    func testCalsSpanishSentenceIsCaught() throws {
        let issue = try XCTUnwrap(notFrench(in: "Cal es su nombre.").first)
        XCTAssertEqual(issue.original, "Cal es su nombre")
        XCTAssertTrue(issue.reason.hasPrefix("This sentence doesn't look like French."))
    }

    // Spanish, Italian, Portuguese and German sentences are each caught.
    func testOtherLanguagesAreCaught() throws {
        let sentences = [
            "Mi hijo juega al baloncesto los sábados.",
            "Mi chiamo Wayne e bevo il tè ogni mattina.",
            "Eu moro perto de Seattle com a minha família.",
            "Ich trinke jeden Morgen eine Tasse Tee.",
        ]
        for sentence in sentences {
            XCTAssertEqual(try notFrench(in: sentence).count, 1, sentence)
        }
    }

    // The card names the language it saw.
    func testCardNamesTheLanguage() throws {
        let english = try XCTUnwrap(notFrench(in: "I can drive my car").first)
        XCTAssertTrue(english.reason.contains("English"))
        let german = try XCTUnwrap(notFrench(in: "Ich trinke jeden Morgen eine Tasse Tee.").first)
        XCTAssertTrue(german.reason.contains("German"))
    }

    // A French sentence between a Spanish and an Italian one is left alone.
    func testOnlyTheOtherLanguagesInAMixAreFlagged() throws {
        let text = "Cal es su nombre. Je bois du thé tous les matins. Mi chiamo Wayne e bevo il tè."
        XCTAssertEqual(try notFrench(in: text).count, 2)
    }

    // MARK: - What isn't judged

    // Two words or fewer are too few to judge, so a short reply or a name passes.
    func testShortSentencesAreNotJudged() throws {
        XCTAssertTrue(try notFrench(in: "Thank you.").isEmpty)
        XCTAssertTrue(try notFrench(in: "Okay.").isEmpty)
        XCTAssertTrue(try notFrench(in: "Hello there!").isEmpty)
    }

    // Three words are enough.
    func testThreeWordsAreJudged() throws {
        XCTAssertEqual(try notFrench(in: "I love you.").count, 1)
    }

    // English in a note is skipped, as notes always are.
    func testEnglishInNotesIsSkipped() throws {
        let text = """
        // Write about your weekend in three sentences.
        /* Use the passé composé with être for movement verbs. */
        Samedi, je suis allé au marché.
        """
        XCTAssertTrue(try notFrench(in: text).isEmpty)
    }

    // An English prompt in a note, with English written under it, is still caught.
    func testEnglishUnderANoteIsCaught() throws {
        let text = """
        // Describe your morning.
        I drank tea and walked the dog.
        """
        XCTAssertEqual(try notFrench(in: text).count, 1)
    }

    // An empty entry raises nothing.
    func testEmptyTextRaisesNothing() throws {
        XCTAssertTrue(try notFrench(in: "").isEmpty)
        XCTAssertTrue(try notFrench(in: "   \n").isEmpty)
    }

    // MARK: - The recognizer on its own

    // The recognizer is sure of plain English and of plain French.
    func testRecognizerDecidesBetweenFrenchAndEnglish() {
        XCTAssertTrue(LanguageFilter.isEnglish("I can drive my car"))
        XCTAssertFalse(LanguageFilter.isEnglish("Je peux conduire ma voiture"))
    }

    // The kind has its card label and its weak-spot names.
    func testKindNames() {
        XCTAssertEqual(IssueKind.notFrench.label, "NOT FRENCH")
        XCTAssertEqual(IssueKind.notFrench.displayName, "Writing in English")
        XCTAssertEqual(IssueKind.notFrench.widgetName, "Pas en français")
    }
}

/// Covers names: a capitalized word anywhere but a sentence's first word is left alone by spelling.
@MainActor
final class NameSpellingTests: XCTestCase {

    /// Reports the given misspellings, as the system spellchecker would.
    private struct FakeSpellChecker: SpellChecker {
        let results: [Misspelling]
        func misspellings(in text: String) -> [Misspelling] { results }
    }

    /// The spelling issues for `text`, with the system reporting `word` as misspelled.
    private func spellingIssues(in text: String, reporting word: String, guesses: [String] = []) throws -> [Issue] {
        let pack = try LanguagePack.french()
        let offset = try XCTUnwrap(text.range(of: word)).lowerBound
        let misspelling = Misspelling(offset: text.distance(from: text.startIndex, to: offset), word: word, guesses: guesses)
        let linter = Linter(
            spellChecker: FakeSpellChecker(results: [misspelling]),
            grammar: pack.grammar,
            lexicon: pack.lexicon,
            explanations: pack.explanations
        )
        return linter.lint(text).filter { $0.kind == .spelling || $0.kind == .accent }
    }

    // A name at the end of a sentence passes.
    func testNameAtTheEndPasses() throws {
        XCTAssertTrue(try spellingIssues(in: "Je vais chez Trader Joe's.", reporting: "Joe's", guesses: ["Joie"]).isEmpty)
    }

    // A name in the middle of a sentence passes.
    func testNameInTheMiddlePasses() throws {
        XCTAssertTrue(try spellingIssues(in: "Nous habitons à Woodinville depuis dix ans.", reporting: "Woodinville").isEmpty)
        XCTAssertTrue(try spellingIssues(in: "Mon fils Elliott joue au basket.", reporting: "Elliott").isEmpty)
    }

    // A name after a comma is still mid-sentence.
    func testNameAfterACommaPasses() throws {
        XCTAssertTrue(try spellingIssues(in: "Samedi, Elliott a un match.", reporting: "Elliott").isEmpty)
    }

    // The first word of a sentence is still checked, since every sentence starts with a capital.
    func testFirstWordIsStillChecked() throws {
        XCTAssertFalse(try spellingIssues(in: "Elliott joue au basket.", reporting: "Elliott").isEmpty)
        XCTAssertFalse(try spellingIssues(in: "Il pleut. Ahdourdui je reste.", reporting: "Ahdourdui").isEmpty)
    }

    // A lowercase misspelling in mid-sentence is still caught.
    func testLowercaseMisspellingIsStillCaught() throws {
        XCTAssertFalse(try spellingIssues(in: "Elle est gentile.", reporting: "gentile", guesses: ["gentille"]).isEmpty)
    }

    // A holiday with a capital still needs its accents.
    func testHolidayStillGetsItsAccents() {
        XCTAssertFalse(OrthographicFilter.isName("Noel", at: 3, in: "Le Noel est beau."))
        XCTAssertTrue(OrthographicFilter.isName("Woodinville", at: 3, in: "Je Woodinville"))
    }
}
