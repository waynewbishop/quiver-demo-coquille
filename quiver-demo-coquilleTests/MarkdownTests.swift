// Copyright 2026 Wayne W Bishop. All rights reserved.
//
//
// Licensed under the Apache License, Version 2.0 (the "License"); you may not use this
// file except in compliance with the License. You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software distributed under
// the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF
// ANY KIND, either express or implied. See the License for the specific language governing
// permissions and limitations under the License.

import XCTest
@testable import quiver_demo_coquille

@MainActor
final class MarkdownTests: XCTestCase {

    // MARK: - Reading lines

    // Each heading level, bullet and numbered marker is read, with the words left alone.
    func testBlocks() {
        XCTAssertEqual(Markdown.line("# Mon week-end"), .init(block: .heading(level: 1), emphasis: nil, text: "Mon week-end"))
        XCTAssertEqual(Markdown.line("### Le soir"), .init(block: .heading(level: 3), emphasis: nil, text: "Le soir"))
        XCTAssertEqual(Markdown.line("- du pain"), .init(block: .bullet, emphasis: nil, text: "du pain"))
        XCTAssertEqual(Markdown.line("* du lait"), .init(block: .bullet, emphasis: nil, text: "du lait"))
        XCTAssertEqual(Markdown.line("+ du café"), .init(block: .bullet, emphasis: nil, text: "du café"))
        XCTAssertEqual(Markdown.line("2. Je mange."), .init(block: .numbered("2."), emphasis: nil, text: "Je mange."))
        XCTAssertEqual(Markdown.line("3) Je dors."), .init(block: .numbered("3)"), emphasis: nil, text: "Je dors."))
    }

    // Text that only looks like Markdown stays a plain paragraph.
    func testLookalikesArePlain() {
        for line in ["#hashtag", "-5 degrés ce matin.", "2026 était une bonne année.", "    - trop loin", "Il est 9.30 h."] {
            XCTAssertEqual(Markdown.line(line).block, .paragraph, line)
            XCTAssertEqual(Markdown.line(line).text, line.trimmingCharacters(in: .whitespaces), line)
        }
    }

    // Emphasis over a whole line is kept; emphasis on a few words becomes spans over its words.
    func testEmphasis() {
        XCTAssertEqual(Markdown.line("**Lundi 9 novembre**"), .init(block: .paragraph, emphasis: .bold, text: "Lundi 9 novembre"))
        XCTAssertEqual(Markdown.line("- *Il pleut.*"), .init(block: .bullet, emphasis: .italic, text: "Il pleut."))
        XCTAssertEqual(Markdown.line("Il fait *très* beau."),
                       .init(block: .paragraph, emphasis: nil, text: "Il fait très beau.", spans: [.init(range: 8..<12, kind: .italic)]))
        XCTAssertEqual(Markdown.line("**Il** fait **beau**"),
                       .init(block: .paragraph, emphasis: nil, text: "Il fait beau",
                             spans: [.init(range: 0..<2, kind: .bold), .init(range: 8..<12, kind: .bold)]))
    }

    // Bold at the start of a line, as in the Parkrun entry, is a span, and a bullet's marker is skipped.
    func testSpansIgnoreMarkersAndLeadingSpaces() {
        let line = Markdown.line("**Ce matin**, j’étais photographe.")
        XCTAssertEqual(line.text, "Ce matin, j’étais photographe.")
        XCTAssertEqual(line.spans, [.init(range: 0..<8, kind: .bold)])
        XCTAssertEqual(Markdown.phrases(in: line), ["Ce matin"])
        let bullet = Markdown.line("- Il fait **très** beau.")
        XCTAssertEqual(Markdown.phrases(in: bullet), ["très"])
    }

    // Asterisks with a space on their inner side, or with nothing to close them, are plain text.
    func testUnmatchedAsterisksArePlain() {
        XCTAssertEqual(Markdown.line("5 * 3 = 15").text, "5 * 3 = 15")
        XCTAssertEqual(Markdown.line("Un *seul astérisque").text, "Un *seul astérisque")
        XCTAssertEqual(Markdown.line("** pas gras **").text, "** pas gras **")
    }

    // MARK: - Masking

    // Masking turns each symbol to a space, so every word keeps its offset.
    func testMaskingKeepsOffsets() {
        let text = "# Titre\n- **Bonjour** !"
        let masked = Markdown.masked(text)
        XCTAssertEqual(masked, "  Titre\n    Bonjour   !")
        XCTAssertEqual(masked.count, text.count)
    }

    // Markdown inside a note belongs to the note, so it isn't read as Markdown.
    func testNotesHideMarkdown() {
        XCTAssertTrue(Markdown.ranges(in: "Il pleut. // **pas du gras**").isEmpty)
        XCTAssertEqual(Markdown.ranges(in: "**Il pleut.** // # note"), [0..<2, 11..<13])
    }

    // Plain text keeps the words and the line breaks, and loses every symbol.
    func testPlainTakesOutTheSymbols() {
        XCTAssertEqual(
            Markdown.plain("# My weekend\n\n**This morning**, I was at the park.\n- It was *very* nice.\n5 * 3 = 15"),
            "My weekend\n\nThis morning, I was at the park.\nIt was very nice.\n5 * 3 = 15"
        )
    }

    // MARK: - Restyling translations

    // Headings, list markers and whole-line emphasis return on the matching English lines.
    func testRestyledFollowsTheSourceLines() {
        let lines = ["# Mon week-end", "", "**Lundi 9 novembre**", "- Il fait *très* beau.", "1. Je mange."].map(Markdown.line)
        let english = "My weekend\n\nMonday, November 9\nThe weather is very nice.\nI eat."
        XCTAssertEqual(
            Markdown.restyled(english, like: lines),
            "# My weekend\n\n**Monday, November 9**\n- The weather is very nice.\n1. I eat."
        )
    }

    // The translator sees the asterisks around emphasized words, and only those.
    func testTranslatableKeepsInlineEmphasisOnly() {
        XCTAssertEqual(Markdown.translatable(Markdown.line("C'était une **longue** journée.")), "C'était une **longue** journée.")
        XCTAssertEqual(Markdown.translatable(Markdown.line("- Il fait **beau** et *chaud*.")), "Il fait **beau** et *chaud*.")
        XCTAssertEqual(Markdown.translatable(Markdown.line("## **Lundi 9 novembre**")), "Lundi 9 novembre")
        XCTAssertEqual(Markdown.translatable(Markdown.line("5 * 3 = 15")), "5 * 3 = 15")
    }

    // Emphasis the translator carried over is kept, with the line's layout put back.
    func testRestyledKeepsEmphasisTheTranslatorCarried() {
        let lines = ["C'était une **longue** journée.", "- Il fait **beau** et *chaud*."].map(Markdown.line)
        let english = "It was a **long** day.\nIt's **nice** and *warm*."
        XCTAssertEqual(Markdown.restyled(english, like: lines), "It was a **long** day.\n- It's **nice** and *warm*.")
        XCTAssertTrue(Markdown.linesMissingEmphasis(in: english, like: lines).isEmpty)
    }

    // An asterisk the translator left unpaired is dropped, unless the French had one too.
    func testRestyledDropsStrayAsterisks() {
        let lines = ["J'ai une pomme **rouge** et une poire *verte*."].map(Markdown.line)
        XCTAssertEqual(
            Markdown.restyled("I have a **red** apple and a *green pear.", like: lines),
            "I have a **red** apple and a green pear."
        )
    }

    // Only lines that lost all their emphasis need their phrases translated alone.
    func testLinesMissingEmphasis() {
        let lines = ["Il fait **beau**.", "Il pleut.", "Il fait *très* froid."].map(Markdown.line)
        let english = "It's nice.\nIt's raining.\nIt's *very* cold."
        XCTAssertEqual(Markdown.linesMissingEmphasis(in: english, like: lines), [0])
    }

    // Emphasized words found again in the English get their symbols back, as whole words only.
    func testRestyledCarriesEmphasisInsideALine() {
        let lines = ["**Ce matin**, j’étais photographe.", "Il fait *très* beau, c’est every day."].map(Markdown.line)
        let english = "This morning, I was a photographer.\nThe weather is very nice, it's every day."
        XCTAssertEqual(
            Markdown.restyled(english, like: lines, spanTranslations: [["This morning."], ["very"]]),
            "**This morning**, I was a photographer.\nThe weather is *very* nice, it's every day."
        )
    }

    // A phrase that translates differently on its own is left plain, and the line is untouched.
    func testRestyledSkipsPhrasesItCannotFind() {
        let lines = [Markdown.line("Il fait **beau**.")]
        XCTAssertEqual(
            Markdown.restyled("The weather is nice.", like: lines, spanTranslations: [["beautiful"]]),
            "The weather is nice."
        )
    }

    // A translation whose lines don't match the source comes back as it was, as plain text.
    func testRestyledLeavesMismatchedLinesAlone() {
        let lines = ["# Titre", "Il pleut."].map(Markdown.line)
        XCTAssertEqual(Markdown.restyled("Title. It's raining.", like: lines), "Title. It's raining.")
    }

    // MARK: - Editor

    /// Reports no misspellings, so the test checks grammar alone.
    private struct SilentSpellChecker: SpellChecker {
        func misspellings(in text: String) -> [Misspelling] { [] }
    }

    /// Translates line for line from a fixed list, and keeps what it was asked to translate.
    private final class LineTranslator: Translator {
        let english: [String: String]
        private(set) var sources: [String] = []

        init(english: [String: String]) {
            self.english = english
        }

        /// Returns each line's English, or the line itself when it isn't in the list.
        func translate(_ text: String) async throws -> String {
            sources.append(text)
            return text.split(separator: "\n", omittingEmptySubsequences: false)
                .map { english[String($0)] ?? String($0) }
                .joined(separator: "\n")
        }
    }

    // The translator never sees the symbols, and the English pane gets the formatting back.
    func testEnglishKeepsTheFormatting() async throws {
        let translator = LineTranslator(english: ["Lundi 9 novembre": "Monday, November 9", "Il pleut.": "It's raining."])
        let pack = try LanguagePack.french()
        let linter = Linter(spellChecker: SilentSpellChecker(), grammar: pack.grammar, lexicon: pack.lexicon, explanations: pack.explanations)
        let model = EditorModel(stats: StatsStore(fileURL: nil), journal: nil, linter: linter, translator: translator)
        model.text = AttributedString("**Lundi 9 novembre**\n\n- Il pleut.")
        model.textDidChange()
        model.lintNow()
        XCTAssertFalse(model.isLocked, "The French should be clean: \(model.blockingIssues.map(\.original))")

        model.isEnglishOn = true
        for _ in 0..<200 {
            guard case .translating = model.english else { break }
            await Task.yield()
        }
        XCTAssertEqual(translator.sources.last, "Lundi 9 novembre\n\nIl pleut.")
        guard case .translated(let english) = model.english else {
            return XCTFail("Expected English, got \(model.english)")
        }
        XCTAssertEqual(english, "**Monday, November 9**\n\n- It's raining.")
    }

    // Bold on a few words goes to the translator with its asterisks, which come back in the English.
    func testEnglishCarriesBoldInsideALine() async throws {
        let translator = LineTranslator(english: [
            "C'était une **longue** journée.": "It was a **long** day.",
        ])
        let pack = try LanguagePack.french()
        let linter = Linter(spellChecker: SilentSpellChecker(), grammar: pack.grammar, lexicon: pack.lexicon, explanations: pack.explanations)
        let model = EditorModel(stats: StatsStore(fileURL: nil), journal: nil, linter: linter, translator: translator)
        model.text = AttributedString("C'était une **longue** journée.")
        model.textDidChange()
        model.lintNow()
        XCTAssertFalse(model.isLocked, "The French should be clean: \(model.blockingIssues.map(\.original))")

        model.isEnglishOn = true
        for _ in 0..<200 {
            guard case .translating = model.english else { break }
            await Task.yield()
        }
        guard case .translated(let english) = model.english else {
            return XCTFail("Expected English, got \(model.english)")
        }
        XCTAssertEqual(english, "It was a **long** day.")
        XCTAssertEqual(translator.sources, ["C'était une **longue** journée."], "No phrase should be translated alone")
    }

    // When the translator drops the asterisks, the bold words are translated on their own
    // and found again in the English line.
    func testEnglishFallsBackToPhrasesWhenEmphasisIsLost() async throws {
        let translator = LineTranslator(english: [
            "**Ce matin**, il pleut.": "This morning, it's raining.",
            "Ce matin": "This morning",
        ])
        let pack = try LanguagePack.french()
        let linter = Linter(spellChecker: SilentSpellChecker(), grammar: pack.grammar, lexicon: pack.lexicon, explanations: pack.explanations)
        let model = EditorModel(stats: StatsStore(fileURL: nil), journal: nil, linter: linter, translator: translator)
        model.text = AttributedString("**Ce matin**, il pleut.")
        model.textDidChange()
        model.lintNow()
        XCTAssertFalse(model.isLocked, "The French should be clean: \(model.blockingIssues.map(\.original))")

        model.isEnglishOn = true
        for _ in 0..<200 {
            guard case .translating = model.english else { break }
            await Task.yield()
        }
        guard case .translated(let english) = model.english else {
            return XCTFail("Expected English, got \(model.english)")
        }
        XCTAssertEqual(english, "**This morning**, it's raining.")
    }

    // A postcard carries the English as plain words, though the pane shows it formatted.
    func testPostcardEnglishHasNoMarkdown() async throws {
        let translator = LineTranslator(english: ["Lundi 9 novembre": "Monday, November 9", "Il pleut.": "It's raining."])
        let pack = try LanguagePack.french()
        let linter = Linter(spellChecker: SilentSpellChecker(), grammar: pack.grammar, lexicon: pack.lexicon, explanations: pack.explanations)
        let model = EditorModel(stats: StatsStore(fileURL: nil), journal: nil, linter: linter, translator: translator)
        model.text = AttributedString("**Lundi 9 novembre**\n\n- Il pleut.")
        model.textDidChange()
        model.lintNow()
        model.setTableau(TableauCatalog.tableau(withID: "le-parc"))
        model.isEnglishOn = true
        for _ in 0..<200 {
            guard case .translating = model.english else { break }
            await Task.yield()
        }
        let postcard = try XCTUnwrap(model.postcardContent)
        XCTAssertEqual(postcard.french, "Il pleut.")
        XCTAssertEqual(postcard.english, "Monday, November 9\n\nIt's raining.")
    }
}
