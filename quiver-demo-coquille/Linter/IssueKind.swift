// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// The rule family that raised an issue. Learner stats are counted per kind.
nonisolated enum IssueKind: String, CaseIterable, Codable, Equatable, Sendable {
    case spelling
    case gender
    case contraction
    case elision
    case agreement
    case lookAlike
    case accent
    case auxiliary
    case participle
    case tense
    case article
    case conjugation
    case siClause
    case futureAfterQuand
    case subjunctive
    case objectPronoun
    case relativePronoun
    case wordChoice
    case avoirExpression
    case negation
    case idiom
    case meaning
    case etOrEst
    case preposition
    case capitalization
    case number
    case quotation
    case notFrench

    /// The short uppercase label shown at the top of an issue card.
    var label: String {
        switch self {
        case .spelling: "SPELLING"
        case .gender: "GENDER"
        case .contraction: "CONTRACTION"
        case .elision: "ELISION"
        case .agreement: "AGREEMENT"
        case .lookAlike: "LOOK-ALIKE"
        case .accent: "ACCENT"
        case .auxiliary: "ÊTRE OR AVOIR"
        case .participle: "PARTICIPLE"
        case .tense: "TENSE"
        case .article: "ARTICLE"
        case .conjugation: "CONJUGATION"
        case .siClause: "SI CLAUSE"
        case .futureAfterQuand: "QUAND + FUTURE"
        case .subjunctive: "SUBJUNCTIVE"
        case .objectPronoun: "OBJECT PRONOUN"
        case .relativePronoun: "RELATIVE PRONOUN"
        case .wordChoice: "WORD CHOICE"
        case .avoirExpression: "AVOIR EXPRESSION"
        case .negation: "NEGATION"
        case .idiom: "IDIOM"
        case .meaning: "DID YOU MEAN"
        case .etOrEst: "ET OR EST"
        case .preposition: "PREPOSITION"
        case .capitalization: "CAPITAL LETTERS"
        case .number: "NUMBERS"
        case .quotation: "QUOTATION"
        case .notFrench: "NOT FRENCH"
        }
    }

    /// The name used for this kind in the learner's weak spots.
    var displayName: String {
        switch self {
        case .spelling: "Spelling"
        case .gender: "Noun gender"
        case .contraction: "Contractions (à + le)"
        case .elision: "Elision (j'aime)"
        case .agreement: "Adjective agreement"
        case .lookAlike: "Look-alike words (ça va)"
        case .accent: "Accents (à, é, ç)"
        case .auxiliary: "Être or avoir (je suis allé)"
        case .participle: "Past participles (il a mangé)"
        case .tense: "Tense (il faisait beau)"
        case .article: "Articles (j'aime le fromage)"
        case .conjugation: "Conjugation (je vais)"
        case .siClause: "Si clauses (si tu viens)"
        case .futureAfterQuand: "Future after quand (quand j'arriverai)"
        case .subjunctive: "Subjunctive (il faut que je fasse)"
        case .objectPronoun: "Object pronouns (je l'ai vu)"
        case .relativePronoun: "Relative pronouns (le livre dont je parle)"
        case .wordChoice: "Word choice (poser une question)"
        case .avoirExpression: "Avoir expressions (j'ai faim)"
        case .negation: "Negation (ne… plus)"
        case .idiom: "Idioms"
        case .meaning: "Meaning (pas encore or plus)"
        case .etOrEst: "Et or est (il est grand)"
        case .preposition: "Prepositions (au Canada)"
        case .capitalization: "Capital letters (le lundi)"
        case .number: "Numbers and times (vingt-deux)"
        case .quotation: "Quotation marks"
        case .notFrench: "Writing in English"
        }
    }

    /// A short French name for the widgets, at A1, so it fits one line on a French face.
    var widgetName: String {
        switch self {
        case .spelling: "Orthographe"
        case .gender: "Genre"
        case .contraction: "Contractions"
        case .elision: "Élision"
        case .agreement: "Accords"
        case .lookAlike: "Homophones"
        case .accent: "Accents"
        case .auxiliary: "Être ou avoir"
        case .participle: "Participes"
        case .tense: "Temps"
        case .article: "Articles"
        case .conjugation: "Conjugaison"
        case .siClause: "Phrases en si"
        case .futureAfterQuand: "Futur après quand"
        case .subjunctive: "Subjonctif"
        case .objectPronoun: "Pronoms"
        case .relativePronoun: "Pronoms relatifs"
        case .wordChoice: "Choix du mot"
        case .avoirExpression: "Expressions avec avoir"
        case .negation: "Négation"
        case .idiom: "Expressions"
        case .meaning: "Sens"
        case .etOrEst: "Et ou est"
        case .preposition: "Prépositions"
        case .capitalization: "Majuscules"
        case .number: "Nombres"
        case .quotation: "Guillemets"
        case .notFrench: "Pas en français"
        }
    }
}
