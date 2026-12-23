// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import XCTest
@testable import quiver_demo_coquille

/// Covers finding quoted text, blanking it for the checker, and warning about a quote
/// that never closes.
@MainActor
final class QuotesTests: XCTestCase {

    /// Reports "Joe" and "potluck" wherever they appear in the text it is given, so a
    /// test can tell whether the checker was shown the quoted word.
    private struct NameSpellChecker: SpellChecker {
        /// The words this checker treats as misspelled.
        private let names = ["Joe", "potluck"]

        func misspellings(in text: String) -> [Misspelling] {
            let characters = Array(text)
            return names.flatMap { word in
                let name = Array(word)
                return characters.indices.compactMap { index in
                    index + name.count <= characters.count && Array(characters[index..<(index + name.count)]) == name
                        ? Misspelling(offset: index, word: word, guesses: [])
                        : nil
                }
            }
            .sorted { $0.offset < $1.offset }
        }
    }

    /// Builds a linter over the bundled pack with the name-reporting spellchecker.
    private func linter() throws -> Linter {
        let pack = try LanguagePack.french()
        return Linter(
            spellChecker: NameSpellChecker(),
            grammar: pack.grammar,
            lexicon: pack.lexicon,
            explanations: pack.explanations
        )
    }

    // MARK: - Finding quotes

    // Straight quotes, curly quotes and guillemets each hold what sits between them.
    func testEveryQuoteStyleIsFound() {
        XCTAssertEqual(Quotes.ranges(in: "a \"bc\" d"), [3..<5])
        XCTAssertEqual(Quotes.ranges(in: "a “bc” d"), [3..<5])
        XCTAssertEqual(Quotes.ranges(in: "a « bc » d"), [3..<7])
    }

    // An apostrophe never ends a quote, so the name stays whole.
    func testApostropheDoesNotEndQuote() {
        let text = "chez \"Mom's Market\"."
        XCTAssertEqual(Quotes.ranges(in: text), [6..<18])
    }

    // Two quotes on one line are separate spans.
    func testTwoQuotesOnOneLine() {
        XCTAssertEqual(Quotes.ranges(in: "\"a\" et \"b\"").count, 2)
    }

    // Masking keeps every offset and every line break.
    func testMaskingKeepsOffsets() {
        let text = "Je suis chez \"Mom's Market\".\nBonjour"
        let masked = Quotes.masked(text)
        XCTAssertEqual(masked.count, text.count)
        XCTAssertEqual(masked, "Je suis chez \"            \".\nBonjour")
    }

    // MARK: - Linting

    // A quoted name is never shown to the checker.
    func testQuotedNameRaisesNothing() throws {
        let linter = try linter()
        XCTAssertTrue(linter.lint("Je suis garé à \"Mom's Market\".").isEmpty)
        XCTAssertTrue(linter.lint("Je suis garé chez « Mom's Market ».").isEmpty)
    }

    // The same name outside quotes is still checked.
    func testUnquotedNameIsStillChecked() throws {
        let issues = try linter().lint("Je suis allé au potluck.")
        XCTAssertTrue(issues.contains { $0.original == "potluck" })
        XCTAssertTrue(try linter().lint("Je suis allé au « potluck ».").isEmpty)
    }

    // The French around a quote is still checked.
    func testFrenchAroundQuoteIsStillChecked() throws {
        let issues = try linter().lint("Je suis gare chez \"Mom's Market\".")
        XCTAssertFalse(issues.isEmpty)
        XCTAssertTrue(issues.allSatisfy { $0.original.lowercased() == "gare" })
    }

    // MARK: - Unclosed quotes

    // A quote with no closing mark is a warning at its opening mark, never an error.
    func testUnclosedQuoteWarnsAtOpeningMark() throws {
        let text = "Je suis allé à \"Mom's Market."
        let issues = try linter().lint(text)
        let warning = try XCTUnwrap(issues.first { $0.kind == .quotation })
        XCTAssertEqual(warning.severity, .warning)
        XCTAssertEqual(warning.offset, 15)
        XCTAssertEqual(warning.length, 1)
        XCTAssertFalse(warning.severity.blocksPlayback)
        XCTAssertFalse(issues.contains { ["Mom", "Market"].contains($0.original) })
    }

    // An unclosed quote only silences the rest of its own line.
    func testUnclosedQuoteStopsAtLineEnd() throws {
        // A lowercase word on the next line, since a capitalized one mid-sentence now reads as a name.
        let issues = try linter().lint("Je suis allé à \"Mom's Market.\nUn potluck.")
        XCTAssertTrue(issues.contains { $0.original == "potluck" })
        XCTAssertEqual(Quotes.unclosed(in: "a \"b\nc"), [2])
    }

    /// A quoted name comes back in the English as written, whatever the translator did to it.
    func testTranslationKeepsQuotedText() {
        XCTAssertEqual(
            Quotes.restoringQuoted(from: "Je travaille sur «coquille».", in: "I'm working on \"shell\"."),
            "I'm working on \"coquille\".")
        XCTAssertEqual(
            Quotes.restoringQuoted(from: "«Le Chat» et «La Maison»", in: "\"The Cat\" and \"The House\""),
            "\"Le Chat\" and \"La Maison\"")
        // A translation that lost or added a quote is left alone.
        XCTAssertEqual(Quotes.restoringQuoted(from: "«a» et «b»", in: "\"x\" and y"), "\"x\" and y")
    }
}
