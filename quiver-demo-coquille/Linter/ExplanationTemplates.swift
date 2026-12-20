// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// The explanation each rule fills in, one per verdict.
nonisolated enum ExplanationKey: String, CaseIterable, Codable, Sendable {
    case articleGender
    case articleGenderPredicted
    case contractedGender
    case articleNumberPlural
    case articleNumberSingular
    case contraction
    case agreementGender
    case agreementNumber
    case agreementGenderAndNumber
    case spelling
    case unknownWord
    case accentMissing
    case accentExtra
    case accentWrong
    case accentNeverUsed
    case accentCheck
    case runTogether
    case lookAlike
    case enArticle
    case wordChoice
    case negation
    case negativeArticle
    case doubledArticle
    case idiom
    case accentAfterVerb
    case accentAfterJusqu
    case accentAfterDans
    case accentAfterAdjective
    case graveAfterSubject
    case graveInIlYA
    case auxiliaryChoice
    case participleWithAvoir
    case participleAfterAvoir
    case participleWithEtre
    case participleAgreesWithObject
    case participleAgreesWithLes
    case tenseInNarrative
    case hyphenatedWords
    case doubleDeterminer
    case doubleDeterminerDrop
    case bareVerbAfterEtre
    case quantityDe
    case infinitiveAfterEtre
    case generalArticle
    case subjectVerb
    case nearFutureInfinitive
    case siClause
    case siClauseResult
    case futureAfterQuand
    case subjunctive
    case objectPronounDirect
    case objectPronounIndirect
    case relativeQue
    case relativeDont
    case meaning
    case etOrEst
    case preposition
    case placePreposition
    case elision
    case elisionContraction
    case possessiveGender
    case possessiveBeforeVowel
    case reflexiveAuxiliary
    case sentenceCapital
    case lowercaseDayOrMonth
    case lowercaseLanguage
    case lowercaseNationality
    case lowercaseJe

    /// The placeholders the rule fills for this key. A template may use any of them and no others.
    var placeholders: Set<String> {
        switch self {
        case .articleGender: ["noun", "gender", "article"]
        case .articleGenderPredicted: ["noun", "gender", "reason", "article"]
        case .contractedGender: ["noun", "gender", "preposition", "article"]
        case .articleNumberPlural: ["noun", "article"]
        case .articleNumberSingular: ["article", "fix"]
        case .contraction: ["preposition", "article", "contraction"]
        case .agreementGender, .agreementNumber, .agreementGenderAndNumber: ["noun", "gender", "number"]
        case .spelling: ["word", "suggestion", "where"]
        case .unknownWord: ["word"]
        case .accentMissing, .accentExtra, .accentWrong: ["word", "suggestion"]
        case .accentNeverUsed: ["word", "letter", "suggestion"]
        case .accentCheck: ["word"]
        case .runTogether: ["word", "fix"]
        case .lookAlike, .wordChoice, .preposition: ["note", "fix"]
        case .placePreposition: ["place", "reason", "fix"]
        case .enArticle: ["fix"]
        case .negation: ["corrected"]
        case .negativeArticle: ["article", "negation", "fix"]
        case .doubledArticle: ["determiner", "fix"]
        case .idiom: ["suggestion", "note"]
        case .accentAfterVerb: ["verb"]
        case .accentAfterJusqu, .accentAfterDans, .graveInIlYA: []
        case .accentAfterAdjective: ["adjective"]
        case .graveAfterSubject: ["subject"]
        case .auxiliaryChoice: ["verb", "fix"]
        case .participleWithAvoir: ["fix"]
        case .participleAfterAvoir: ["verb", "fix"]
        case .participleWithEtre: ["subject", "fix"]
        case .participleAgreesWithObject: ["object", "fix"]
        case .participleAgreesWithLes: ["fix", "feminine"]
        case .tenseInNarrative: ["anchor", "present", "fix"]
        case .hyphenatedWords: ["word", "fix"]
        case .doubleDeterminer: ["first", "second"]
        case .doubleDeterminerDrop: ["drop", "keep"]
        case .bareVerbAfterEtre: ["form"]
        case .quantityDe: ["quantity"]
        case .infinitiveAfterEtre: ["verb", "fix"]
        case .generalArticle: ["verb", "fix"]
        case .subjectVerb: ["subject", "verb", "fix"]
        case .nearFutureInfinitive: ["fix"]
        case .siClause: ["tense", "fix"]
        case .siClauseResult: ["tense", "other", "fix"]
        case .subjunctive, .futureAfterQuand: ["trigger", "fix"]
        case .objectPronounDirect, .objectPronounIndirect: ["verb", "fix"]
        case .relativeQue: ["subject"]
        case .relativeDont: ["phrase"]
        case .meaning: ["note"]
        case .etOrEst: ["fix"]
        case .elision, .elisionContraction: ["word", "fix"]
        case .sentenceCapital, .lowercaseDayOrMonth, .lowercaseLanguage, .lowercaseNationality, .lowercaseJe: ["word", "fix"]
        case .possessiveGender: ["noun", "gender", "fix"]
        case .possessiveBeforeVowel, .reflexiveAuxiliary: ["fix"]
        }
    }
}

/// A verdict worded twice: a hint that names the rule without the answer, and the
/// full reason shown once the learner asks for the fix.
nonisolated struct Explanation: Equatable, Sendable {
    let hint: String
    let reason: String
}

/// The bundled explanation templates, such as "{noun} is {gender}, so the article is {article}."
///
/// The rules decide every verdict; a template only words it. Editing the JSON file
/// changes the explanations without touching code.
nonisolated struct ExplanationTemplates: Sendable {

    /// One template, its hint, and a worked example, as stored in `fr.explanations.json`.
    struct Entry: Codable, Sendable {
        /// The rule without the answer, so the learner can try the fix first. Falls back to `template`.
        let hint: String?
        let template: String
        let example: String
    }

    /// Thrown when the templates file lacks an entry a rule needs.
    struct MissingEntry: Error, Equatable {
        let key: String
    }

    /// Thrown when a template names a placeholder its rule never fills, which would
    /// otherwise show the learner a raw "{name}".
    struct UnknownPlaceholder: Error, Equatable {
        let key: String
        let placeholder: String
    }

    private let entries: [ExplanationKey: Entry]

    /// Decodes the templates and checks that every key has an entry whose placeholders its rule fills.
    ///
    /// - Throws: `MissingEntry` when a key has no template, `UnknownPlaceholder` when a
    ///   hint or template names a value its rule never supplies, or a decoding error.
    init(data: Data) throws {
        let decoded = try JSONDecoder().decode([String: Entry].self, from: data)
        var entries: [ExplanationKey: Entry] = [:]
        for key in ExplanationKey.allCases {
            guard let entry = decoded[key.rawValue] else {
                throw MissingEntry(key: key.rawValue)
            }
            for text in [entry.template, entry.hint ?? ""] {
                if let unknown = Self.placeholders(in: text).subtracting(key.placeholders).sorted().first {
                    throw UnknownPlaceholder(key: key.rawValue, placeholder: unknown)
                }
            }
            entries[key] = entry
        }
        self.entries = entries
    }

    /// Fills the hint's and the template's `{placeholders}` with the given values.
    func render(_ key: ExplanationKey, _ values: [String: String]) -> Explanation {
        guard let entry = entries[key] else {
            preconditionFailure("Explanation templates were validated at load; \(key.rawValue) is missing")
        }
        let reason = Self.fill(entry.template, values)
        return Explanation(hint: entry.hint.map { Self.fill($0, values) } ?? reason, reason: reason)
    }

    /// Returns the `{name}` placeholders in `text`.
    static func placeholders(in text: String) -> Set<String> {
        Set(text.matches(of: /\{([A-Za-z]+)\}/).map { String($0.output.1) })
    }

    /// Replaces each `{name}` in `text` with its value.
    private static func fill(_ text: String, _ values: [String: String]) -> String {
        var text = text
        for (name, value) in values {
            text = text.replacingOccurrences(of: "{\(name)}", with: value)
        }
        return text
    }
}
