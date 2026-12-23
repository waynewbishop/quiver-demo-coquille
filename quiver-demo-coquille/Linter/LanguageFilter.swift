// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation
import NaturalLanguage

/// Catches whole sentences written in English, or in Spanish, Italian, Portuguese or German.
///
/// The Mac's French spellchecker also accepts English words, and Lexique holds a few
/// English spellings as French words ("car", "drive"), so "I can drive my car" would
/// otherwise pass as clean French and unlock play and the English pane. Apple's own
/// language recognizer decides, sentence by sentence, among French and these five. Spanish,
/// Italian and Portuguese matter most: "Cal es su nombre" is Spanish, yet every word of
/// it is also a French word.
/// Short sentences are left alone, since a name or two can't be judged fairly.
struct LanguageFilter: LinguisticFilter {
    let identifier = "orthography.language"
    let layer = LinguisticLayer.orthography
    let targetLevel = CefrLevel.a1

    /// The fewest words a sentence needs before it's judged.
    static let minimumWords = 3
    /// How sure the recognizer must be that a sentence isn't French.
    static let confidence = 0.9
    /// The languages the recognizer chooses among, and each one's name for the card.
    static let others: [(language: NLLanguage, name: String)] = [
        (.english, "English"), (.spanish, "Spanish"), (.italian, "Italian"),
        (.portuguese, "Portuguese"), (.german, "German"),
    ]

    func evaluate(_ context: LintContext) -> [Issue] {
        Self.sentences(in: context.text).compactMap { issue(for: $0, in: context) }
    }

    /// The issue for one sentence, or nil when it's French or too short to judge.
    private func issue(for sentence: Range<String.Index>, in context: LintContext) -> Issue? {
        let text = context.text
        let offset = text.distance(from: text.startIndex, to: sentence.lowerBound)
        let end = text.distance(from: text.startIndex, to: sentence.upperBound)
        let words = context.tokens.filter { $0.offset >= offset && $0.end <= end && $0.text.contains(where: \.isLetter) }
        guard words.count >= Self.minimumWords, let first = words.first, let last = words.last else { return nil }
        guard let language = Self.otherLanguage(of: String(text[sentence])) else { return nil }
        let start = text.index(text.startIndex, offsetBy: first.offset)
        let stop = text.index(text.startIndex, offsetBy: last.end)
        return Issue(
            kind: .notFrench,
            severity: .error,
            offset: first.offset,
            length: last.end - first.offset,
            original: String(text[start..<stop]),
            replacement: nil,
            reason: "This sentence doesn't look like French. It looks like \(language). Coquille checks French, so try writing it in French.",
            hint: "This sentence doesn't look like French. Try saying it in French.",
            source: "Apple language recognizer"
        )
    }

    /// The name of the language Apple's recognizer is sure `sentence` is written in, or nil
    /// when it may be French. Sure means French gets no more than a tenth of the weight,
    /// however the rest splits, since short Spanish and Portuguese look alike.
    static func otherLanguage(of sentence: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.french] + others.map(\.language)
        recognizer.processString(sentence)
        let hypotheses = recognizer.languageHypotheses(withMaximum: others.count + 1)
        guard (hypotheses[.french] ?? 0) <= 1 - confidence,
              let top = others.max(by: { (hypotheses[$0.language] ?? 0) < (hypotheses[$1.language] ?? 0) })
        else { return nil }
        return top.name
    }

    /// Whether Apple's recognizer is sure `sentence` is English rather than French.
    static func isEnglish(_ sentence: String) -> Bool {
        otherLanguage(of: sentence) == "English"
    }

    /// The text's sentences, as Apple's tokenizer finds them.
    static func sentences(in text: String) -> [Range<String.Index>] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex)
    }
}
