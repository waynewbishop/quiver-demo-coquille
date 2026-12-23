// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// Runs a small, ordered collection of linguistic filters and resolves their issues.
struct Linter {

    let filters: [any LinguisticFilter]
    /// Tags each pass's tokens for the grammar rules; `nil` leaves every word without a verdict.
    let tag: (@Sendable ([Token]) -> TaggedText)?

    /// Builds the pipeline: the English check, then spelling, then each of the grammar's rules as its own filter.
    init(
        spellChecker: any SpellChecker,
        grammar: any Grammar,
        lexicon: Lexicon,
        explanations: ExplanationTemplates
    ) {
        let spelling = OrthographicFilter(spellChecker: spellChecker, lexicon: lexicon, explanations: explanations)
        // The language check runs first, so an English sentence is one issue, not many.
        filters = [LanguageFilter(), spelling] + grammar.rules.map { GrammarRuleFilter(rule: $0) }
        tag = { grammar.tag($0) }
    }

    /// Builds a pipeline from any filters, in the order they should run.
    init(filters: [any LinguisticFilter], tag: (@Sendable ([Token]) -> TaggedText)? = nil) {
        self.filters = filters
        self.tag = tag
    }

    /// Returns every issue in `text` from the filters at or below `level`, ordered by
    /// position, with no two issues overlapping. The default level runs every filter.
    ///
    /// The learner's notes, quoted text and Markdown symbols are blanked out first, so no
    /// filter ever sees them, while every issue's offsets still match `text`. A quote that
    /// never closes raises a warning at its opening mark.
    func lint(_ text: String, through level: CefrLevel = .c2) -> [Issue] {
        let withoutNotes = Notes.masked(text)
        let context = LintContext(text: Markdown.masked(Quotes.masked(withoutNotes)), tag: tag)
        let active = filters.filter { $0.targetLevel <= level }
        let issues = active.flatMap { $0.evaluate(context) } + Quotes.unclosedIssues(in: withoutNotes)
        return ResolutionMatrix.resolve(issues)
    }
}
