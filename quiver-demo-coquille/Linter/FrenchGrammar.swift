// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// The version 1 French rules: article gender, contractions, adjacent adjective
/// agreement, look-alike words, word choice, the ne… plus warning, and idiom suggestions.
///
/// Every rule prefers silence to a guess. A learning app must never flag correct
/// French as wrong, so a rule skips any word the lexicon marks as ambiguous (both
/// genders, or a noun that is also a verb in a verb position) rather than risk a
/// false error. Only known-noun mismatches and the closed rules raise errors; the
/// gender model's guesses are always warnings.
nonisolated struct FrenchGrammar: Grammar {

    let lexicon: Lexicon
    let explanations: ExplanationTemplates
    /// Predicts gender for nouns missing from the lexicon; `nil` until a trained model ships.
    let genderPredictor: (any GenderPredictor)?
    /// Decides whether le, la, les or l' is an article or a pronoun from the words
    /// around it; `nil` leaves the decision to the hand rule alone.
    var articleModel: ContextDecider? = nil
    /// Decides whether a word Lexique lists as both is an adjective or a noun.
    var adjectiveOrNounModel: ContextDecider? = nil
    /// Decides whether a form of avoir or être is a helper verb or a main verb.
    var helperOrMainModel: ContextDecider? = nil
    /// Decides whether a word Lexique lists as both is a noun or a verb.
    var nounOrVerbModel: ContextDecider? = nil
    /// Every listed phrase, from `fr.patterns.json`: look-alikes, word choices, idioms and meaning questions.
    var patterns = PhrasePatterns()
    /// Every place name, from `fr.places.json`. Countries, and the regions and cities whose listings agree, are judged.
    var places = PlaceCatalog()
    /// Decides whether et or est belongs from the words around it; `nil` leaves both unchecked.
    var etOrEstModel: EtOrEstModel? = nil

    /// How likely the other word must be before et or est is called an error.
    static let etOrEstCertainty = 0.95
    /// How likely the other word must be before the learner is asked which they meant.
    ///
    /// Asking whenever the model is unsure would question most correct et and est. At
    /// this cutoff the Notebook measured, on held-out treebank text, questions on 3.9%
    /// of correct et and est and errors on 0.6%, while a swapped word is caught as an
    /// error 41.3% of the time and asked about 39.5%. The phrasebook's 161 et and est
    /// raise nothing.
    static let etOrEstQuestion = 0.8

    /// How sure the tagger must be of a word's part of speech before a rule acts on it.
    static let tagCertainty = 0.95

    /// How strongly the tagger must lean toward adjective before "difficile a comprendre"
    /// counts as an adjective, an a and an infinitive. The infinitive already rules out
    /// avoir after a noun subject in correct French, so this check only needs to keep a
    /// noun subject ("le malade a dormi") out of the rule.
    static let adjectiveLean = 0.8

    /// The part-of-speech layer built from this grammar's lexicon and deciders.
    var tagger: FrenchTagger {
        FrenchTagger(
            lexicon: lexicon, articleOrPronoun: articleModel, adjectiveOrNoun: adjectiveOrNounModel,
            helperOrMain: helperOrMainModel, nounOrVerb: nounOrVerbModel
        )
    }

    /// Decides the ambiguous words once, for every rule in a pass to read.
    func tag(_ tokens: [Token]) -> TaggedText {
        tagger.tag(tokens)
    }

    /// The probability a model guess needs before it becomes a warning.
    ///
    /// The nouns that reach the model are mostly loanwords and new words, which
    /// follow French endings less often than the nouns it was tested on: at 0.8 it
    /// called "un selfie" and "une appli" wrong. A high bar keeps it to the cases
    /// where the ending rule really holds.
    static let predictionThreshold = 0.95

    /// The French rule families in the order they run, each with the layer it
    /// demonstrates and the CEFR level at which its feedback is introduced.
    ///
    /// The order matters: when two issues of the same severity cover the same words,
    /// the resolution matrix keeps the one from the earlier rule.
    var rules: [GrammarRule] {
        // Each kind of listed phrase becomes a word trie once, when the pipeline is built,
        // so a lint pass walks the text once per kind instead of trying every phrase.
        let lists = [PhrasePattern.Kind.lookAlike, .wordChoice, .idiom, .meaning, .preposition].map { kind in
            let entries = patterns.entries(of: kind)
            return (kind: kind, entries: entries, trie: PhraseTrie(phrases: entries.map(\.matchWords)))
        }
        let countries = places.countries.sorted { $0.key < $1.key }
        let countryTrie = PhraseTrie(phrases: countries.map { PhrasePattern.words(of: $0.key) })
        let regionsAndCities = regionAndCityPrepositions()
        let regionTrie = PhraseTrie(phrases: regionsAndCities.map { PhrasePattern.words(of: $0.name) })
        return [
            GrammarRule(identifier: "grammar.gender", layer: .localMorphosyntax, targetLevel: .a1) {
                articleGenderIssues(in: $0) + contractedGenderIssues(in: $0) + possessiveGenderIssues(in: $0)
                    + determinerGenderIssues(in: $0)
            },
            GrammarRule(identifier: "grammar.gender.predicted", layer: .localMorphosyntax, targetLevel: .a1) {
                predictedGenderIssues(in: $0)
            },
            GrammarRule(identifier: "grammar.contraction", layer: .localMorphosyntax, targetLevel: .a1) {
                contractionIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.elision", layer: .orthography, targetLevel: .a1) {
                elisionIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.accent", layer: .localMorphosyntax, targetLevel: .a1) {
                accentIssues(in: $0)
            },
            GrammarRule(identifier: "grammar.auxiliary", layer: .relationalGrammar, targetLevel: .a2) {
                auxiliaryIssues(in: $0) + reflexiveAuxiliaryIssues(in: $0.tokens) + participleAfterAvoirIssues(in: $0.tokens)
                    + etreForAvoirIssues(in: $0.tokens) + missingHelperIssues(in: $0.tokens)
                    + missingAvoirIssues(in: $0.tokens) + articleBeforeParticipleIssues(in: $0.tokens)
                    + missingReflexiveHelperIssues(in: $0.tokens) + missingHelperAfterNounIssues(in: $0.tokens)
                    + reflexiveWithAvoirIssues(in: $0.tokens) + reflexiveVerbFormIssues(in: $0.tokens)
                    + negatedParticipleWithoutHelperIssues(in: $0.tokens)
            },
            // Before conjugation, so "il faut que je va" gets the subjunctive aille, not vais.
            GrammarRule(identifier: "grammar.subjunctive", layer: .relationalGrammar, targetLevel: .b1) {
                subjunctiveIssues(in: $0.tokens) + subjunctiveAfterApresQueIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.objectPronoun", layer: .relationalGrammar, targetLevel: .b1) {
                objectPronounIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.relativePronoun", layer: .relationalGrammar, targetLevel: .b1) {
                relativeQuiIssues(in: $0) + relativeDontIssues(in: $0)
            },
            GrammarRule(identifier: "grammar.conjugation", layer: .relationalGrammar, targetLevel: .a1) { sentence in
                // Je, tu, il… after que are judged now ("parce que j'était"), so a verb the
                // subjunctive rule already fixed ("il faut que je va") isn't flagged twice.
                let subjunctive = subjunctiveIssues(in: sentence.tokens) + subjunctiveAfterApresQueIssues(in: sentence.tokens)
                let found = conjugationIssues(in: sentence.tokens) + nearFutureIssues(in: sentence.tokens)
                    + nounSubjectAgreementIssues(in: sentence.tokens)
                return found.filter { issue in
                    !subjunctive.contains { other in
                        other.offset < issue.offset + issue.length && issue.offset < other.offset + other.length
                    }
                }
            },
            GrammarRule(identifier: "grammar.siClause", layer: .relationalGrammar, targetLevel: .b1) {
                siClauseIssues(in: $0.tokens) + siResultIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.futureAfterQuand", layer: .relationalGrammar, targetLevel: .b1) {
                futureAfterQuandIssues(in: $0.tokens) + conditionalAfterQuandIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.participle", layer: .relationalGrammar, targetLevel: .a2) {
                participleWithEtreIssues(in: $0.tokens) + reflexiveParticipleIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.hyphen", layer: .orthography, targetLevel: .a1) {
                hyphenatedWordIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.doubleDeterminer", layer: .localMorphosyntax, targetLevel: .a1) {
                // "mon l'ami", and with an adjective between: "une nouvelle l'appli".
                doubleDeterminerIssues(in: $0) + doubledArticleIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.quantityDe", layer: .relationalGrammar, targetLevel: .a2) { sentence in
                // The word-choice list already fixes "j'ai beaucoup des amis": no second flag.
                let listed = patternIssues(in: sentence, list: lists[1])
                let found = quantityArticleIssues(in: sentence.tokens).filter { issue in
                    !listed.contains { other in
                        other.offset < issue.offset + issue.length && issue.offset < other.offset + other.length
                    }
                }
                return quantityDesAfterParticipleIssues(in: sentence.tokens) + found
            },
            GrammarRule(identifier: "grammar.etreForm", layer: .relationalGrammar, targetLevel: .a2) {
                verbFormAfterEtreIssues(in: $0)
            },
            GrammarRule(identifier: "grammar.precedingObject", layer: .relationalGrammar, targetLevel: .b1) {
                precedingObjectAgreementIssues(in: $0)
            },
            GrammarRule(identifier: "grammar.narrativeTense", layer: .contextualSemantics, targetLevel: .b1) {
                narrativeTenseIssues(in: $0) + presentAfterPastAnchorIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.article", layer: .localMorphosyntax, targetLevel: .a2) {
                generalArticleIssues(in: $0.tokens) + negativeArticleIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.articleNumber", layer: .localMorphosyntax, targetLevel: .a1) {
                articleNumberIssues(in: $0)
            },
            GrammarRule(identifier: "grammar.agreement", layer: .localMorphosyntax, targetLevel: .a1) {
                agreementIssues(in: $0) + prenominalAdjectiveIssues(in: $0)
            },
            GrammarRule(identifier: "grammar.lookAlike", layer: .orthography, targetLevel: .a1) {
                patternIssues(in: $0, list: lists[0]) + commeCiIssues(in: $0.tokens) + soundAlikeLinkIssues(in: $0.tokens)
                    + commaAfterMaisIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.wordChoice", layer: .contextualSemantics, targetLevel: .a2) {
                patternIssues(in: $0, list: lists[1]) + ageIssues(in: $0.tokens) + ilYaWithPresentIssues(in: $0.tokens)
                    + infinitiveAfterContinuerIssues(in: $0.tokens) + infinitiveAfterPrepositionIssues(in: $0.tokens)
                    + infinitiveAfterModalIssues(in: $0.tokens) + missingQueIssues(in: $0.tokens)
                    + parceQueBeforeNounIssues(in: $0.tokens) + feelingAdjectiveIssues(in: $0.tokens)
                    + cestAdjectiveInfinitiveIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.negation", layer: .relationalGrammar, targetLevel: .a2) {
                negationIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.idiom", layer: .contextualSemantics, targetLevel: .b2) {
                patternIssues(in: $0, list: lists[2])
            },
            GrammarRule(identifier: "grammar.meaning", layer: .contextualSemantics, targetLevel: .a2) {
                patternIssues(in: $0, list: lists[3]) + farewellAsTimeIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.etOrEst", layer: .orthography, targetLevel: .a1) {
                etOrEstIssues(in: $0)
            },
            GrammarRule(identifier: "grammar.preposition", layer: .relationalGrammar, targetLevel: .a1) {
                countryIssues(in: $0.tokens, countries: countries, trie: countryTrie)
                    + missingPlacePrepositionIssues(in: $0.tokens, countries: countries, trie: countryTrie)
                    + regionAndCityIssues(in: $0.tokens, places: regionsAndCities, trie: regionTrie)
                    + allerWithoutAIssues(in: $0.tokens)
                    + enArticleIssues(in: $0.tokens)
                    + patternIssues(in: $0, list: lists[4])
            },
            GrammarRule(identifier: "grammar.sentenceCapital", layer: .orthography, targetLevel: .a1) {
                sentenceCapitalIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.lowercase", layer: .orthography, targetLevel: .a1) {
                lowercaseIssues(in: $0.tokens)
            },
            GrammarRule(identifier: "grammar.number", layer: .orthography, targetLevel: .a1) {
                numberWordIssues(in: $0.tokens) + oneAgreementIssues(in: $0)
                    + heureIssues(in: $0.tokens) + timeFormatIssues(in: $0.tokens)
            }
        ]
    }

    // MARK: - Word lists

    /// Singular articles and the gender each one marks.
    private static let articles: [String: (gender: Gender, isDefinite: Bool)] = [
        "le": (.masculine, true), "la": (.feminine, true),
        "un": (.masculine, false), "une": (.feminine, false)
    ]

    /// Subject pronouns that can open "il dort plus".
    private static let subjectPronouns: Set<String> = [
        "je", "j'", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles"
    ]

    /// Words that sit between a subject and its verb, as in "il y a", "elle l'a" or "il n'a".
    private static let preverbalWords: Set<String> = [
        "y", "en", "le", "la", "les", "l'", "lui", "leur", "me", "m'", "te", "t'", "se", "s'", "nous", "vous",
        "ne", "n'"
    ]

    /// Words Lexique lists as adjectives that, right after a noun, almost always start
    /// something else: "une douche tous les matins", "des photos sur le mur".
    private static let nonAgreeingAfterNoun: Set<String> = [
        "tout", "toute", "tous", "toutes", "sur"
    ]

    /// Words that, after le or la, start a superlative rather than name a noun:
    /// "la plus belle journée", "le moins cher".
    static let superlativeMarkers: Set<String> = ["plus", "moins"]

    /// Pronouns that a relative que can follow, as in "ce qu'il dit".
    private static let relativeAntecedents: Set<String> = [
        "ce", "c'", "celui", "celle", "ceux", "celles", "tout"
    ]

    /// Preposition + article pairs that French always contracts.
    private static let contractions: [String: String] = [
        "à le": "au", "à les": "aux", "de le": "du", "de les": "des"
    ]

    /// Determiners that can open a noun phrase, with the gender and number each marks.
    /// Possessives such as mon also precede feminine nouns (mon amie), so they mark no gender.
    private static let determiners: [String: (gender: Gender?, number: GrammaticalNumber?)] = [
        "le": (.masculine, .singular), "la": (.feminine, .singular), "l'": (nil, .singular),
        "les": (nil, .plural), "un": (.masculine, .singular), "une": (.feminine, .singular),
        "des": (nil, .plural), "du": (.masculine, .singular), "au": (.masculine, .singular),
        "aux": (nil, .plural), "ce": (.masculine, .singular), "cet": (.masculine, .singular),
        "cette": (.feminine, .singular), "ces": (nil, .plural),
        "mon": (nil, .singular), "ton": (nil, .singular), "son": (nil, .singular),
        "ma": (.feminine, .singular), "ta": (.feminine, .singular), "sa": (.feminine, .singular),
        "mes": (nil, .plural), "tes": (nil, .plural), "ses": (nil, .plural),
        "notre": (nil, .singular), "votre": (nil, .singular), "leur": (nil, .singular),
        "nos": (nil, .plural), "vos": (nil, .plural), "leurs": (nil, .plural),
        "quelques": (nil, .plural), "plusieurs": (nil, .plural)
    ]

    // MARK: - Article gender

    /// Flags le/la/un/une before a known noun of the other gender.
    private func articleGenderIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        return articleNounPairs(in: text).compactMap { index, marked in
            let article = tokens[index]
            let noun = tokens[index + 1]
            guard let gender = knownGender(of: noun), gender != marked.gender else { return nil }
            let expected = marked.isDefinite ? gender.definiteArticle : gender.indefiniteArticle
            return issue(
                .gender, .error, from: index, through: index + 1, in: tokens,
                replacement: matchingCase(of: article.text, expected) + article.gap + noun.text,
                explanation: explanations.render(.articleGender, [
                    "noun": noun.text, "gender": gender.rawValue, "article": expected
                ]),
                source: "Lexique · known noun"
            )
        }
    }

    /// The gender of a singular noun the rules can be sure of, or nil.
    ///
    /// A capitalised country takes its gender from its own article, whatever Lexique says
    /// about the common noun: Lexique lists canada as feminine, but it's le Canada.
    private func knownGender(of noun: Token) -> Gender? {
        if noun.text.first?.isUppercase == true, let article = places.countries[noun.text] {
            switch article {
            case "le": return .masculine
            case "la": return .feminine
            default: return nil
            }
        }
        // "un fois" → "une fois": fois is listed as plural, but it's singular after un or une.
        guard let entry = lexicon.noun(noun.normalized),
              entry.number != .plural || Self.singularDespitePluralReading.contains(noun.normalized) else { return nil }
        return entry.gender
    }

    /// Demonstratives, quel and aucun, each with the gender it marks and its two forms.
    private static let otherDeterminers: [String: (masculine: String, feminine: String)] = [
        "ce": ("ce", "cette"), "cet": ("ce", "cette"), "cette": ("ce", "cette"),
        "quel": ("quel", "quelle"), "quelle": ("quel", "quelle"),
        "aucun": ("aucun", "aucune"), "aucune": ("aucun", "aucune")
    ]

    /// Words whose listed gender misleads after a determiner: slang, loanwords, and "tombait pile".
    private static let unjudgedAfterDeterminer: Set<String> = ["putain", "pile", "team"]

    /// Flags ce, cet, cette, quel, quelle, aucun or aucune that doesn't suit a known singular
    /// noun: "ce maison" → "cette maison", "ce ami" → "cet ami", "quel maison" → "quelle maison".
    ///
    /// Ce is also a pronoun and quelle often comes before être or avoir, so their forms stay
    /// silent, and a word that can also be an adjective counts only when the tagger is sure,
    /// except that ce before a masculine vowel sound is wrong either way. An h word that
    /// isn't a known mute h leaves ce and cet alone, as Lexique doesn't record which it takes.
    private func determinerGenderIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        return tokens.indices.dropLast().compactMap { index in
            let determiner = tokens[index]
            let noun = tokens[index + 1]
            let word = noun.normalized
            guard let forms = Self.otherDeterminers[determiner.normalized], determiner.isAdjacentToNext,
                  noun.text.first?.isUppercase == false, !word.hasSuffix("'"), Self.articles[word] == nil,
                  !isForm(word, of: "être"), !isForm(word, of: "avoir"), !Self.unjudgedAfterDeterminer.contains(word),
                  !Self.superlativeMarkers.contains(word), !lexicon.isInfinitive(word),
                  let gender = knownGender(of: noun) else { return nil }
            let needsCet = determiner.normalized == "ce" && gender == .masculine && takesElision(noun)
            guard needsCet || lexicon.adjectiveLemmas(of: word).isEmpty
                    || text.isNoun(index + 1, certainty: Self.tagCertainty) else { return nil }
            var expected = gender == .masculine ? forms.masculine : forms.feminine
            if expected == "ce" {
                if word.first == "h", !takesElision(noun) { return nil }
                if takesElision(noun) { expected = "cet" }
            }
            guard expected != determiner.normalized else { return nil }
            return issue(
                .gender, .error, from: index, through: index + 1, in: tokens,
                replacement: matchingCase(of: determiner.text, expected) + determiner.gap + noun.text,
                explanation: explanations.render(.articleGender, [
                    "noun": noun.text, "gender": gender.rawValue, "article": expected
                ]),
                source: "Lexique · determiner"
            )
        }
    }

    /// Each possessive that marks a gender, with its masculine and feminine forms.
    private static let possessives: [String: (gender: Gender, masculine: String, feminine: String)] = [
        "mon": (.masculine, "mon", "ma"), "ton": (.masculine, "ton", "ta"), "son": (.masculine, "son", "sa"),
        "ma": (.feminine, "mon", "ma"), "ta": (.feminine, "ton", "ta"), "sa": (.feminine, "son", "sa")
    ]

    /// Flags mon, ton or son before a known feminine noun ("mon mère" → "ma mère"), ma, ta
    /// or sa before a known masculine one ("sa frère" → "son frère"), and ma, ta or sa
    /// before a vowel sound, where French uses mon, ton and son even for a feminine noun
    /// ("ma amie" → "mon amie").
    ///
    /// A word starting with h is judged only when it's a known mute h, since "ma hache" is
    /// correct and Lexique doesn't record which h is which.
    private func possessiveGenderIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        return tokens.indices.dropLast().compactMap { index in
            let possessive = tokens[index]
            let noun = tokens[index + 1]
            let word = noun.normalized
            guard let forms = Self.possessives[possessive.normalized], possessive.isAdjacentToNext,
                  noun.text.first?.isLowercase == true else { return nil }
            // "le son de la radio", "un ton sec": son and ton are nouns after a determiner.
            if index > 0, tokens[index - 1].isAdjacentToNext, Self.determiners[tokens[index - 1].normalized] != nil { return nil }
            // "sa va" and "sa fait" are ça, which the look-alike list fixes. The tagger can't
            // help here, since after a possessive it reads almost any word as a noun, so a verb
            // form after sa is skipped. After the other possessives it's judged as a noun:
            // voiture is also a form of voiturer.
            if possessive.normalized == "sa", lexicon.isVerb(word) { return nil }

            let fix: String
            let explanation: Explanation
            if takesElision(noun) {
                guard forms.gender == .feminine,
                      lexicon.noun(word) != nil || !lexicon.adjectiveLemmas(of: word).isEmpty else { return nil }
                fix = forms.masculine
                explanation = explanations.render(.possessiveBeforeVowel, ["fix": fix + " " + word])
            } else {
                guard !noun.startsWithVowelOrH, let gender = knownGender(of: noun), gender != forms.gender else { return nil }
                // A word that can also be an adjective counts only when the tagger is sure it's the noun.
                if !lexicon.adjectiveLemmas(of: word).isEmpty,
                   !text.isNoun(index + 1, certainty: Self.tagCertainty) { return nil }
                fix = gender == .masculine ? forms.masculine : forms.feminine
                explanation = explanations.render(.possessiveGender, [
                    "noun": noun.text, "gender": gender.rawValue, "fix": fix + " " + word
                ])
            }
            return issue(
                .gender, .error, from: index, through: index + 1, in: tokens,
                replacement: matchingCase(of: possessive.text, fix) + possessive.gap + noun.text,
                explanation: explanation,
                source: "Lexique · known noun"
            )
        }
    }

    /// Warns when the gender model is sure an unknown noun takes the other article.
    ///
    /// Only nouns missing from the lexicon reach the model, so this rule never
    /// disagrees with `articleGenderIssues`; it covers the words that rule can't.
    private func predictedGenderIssues(in text: TaggedText) -> [Issue] {
        guard let genderPredictor else { return [] }
        let tokens = text.tokens
        return articleNounPairs(in: text).compactMap { index, marked in
            let article = tokens[index]
            let noun = tokens[index + 1]
            let word = noun.normalized
            guard lexicon.noun(word) == nil,
                  !lexicon.contains(word),
                  let prediction = genderPredictor.gender(of: word),
                  prediction.gender != marked.gender,
                  prediction.probability >= Self.predictionThreshold,
                  // Without an ending of two letters or more, there's no rule to teach.
                  let ending = prediction.ending.map({ "-\($0)" }) else { return nil }
            let expected = marked.isDefinite ? prediction.gender.definiteArticle : prediction.gender.indefiniteArticle
            return issue(
                .gender, .warning, from: index, through: index + 1, in: tokens,
                replacement: matchingCase(of: article.text, expected) + article.gap + noun.text,
                explanation: explanations.render(.articleGenderPredicted, [
                    "noun": noun.text,
                    "gender": prediction.gender.rawValue,
                    "reason": "words ending in \(ending) usually are.",
                    "article": expected
                ]),
                source: "Quiver prediction · ending \(ending)"
            )
        }
    }

    /// Finds each le/la/un/une that directly marks the gender of the word after it.
    ///
    /// Both gender rules share these skips, so a known noun and a predicted one are
    /// judged in exactly the same positions.
    private func articleNounPairs(in text: TaggedText) -> [(index: Int, marked: (gender: Gender, isDefinite: Bool))] {
        let tokens = text.tokens
        return tokens.indices.dropLast().compactMap { index in
            let article = tokens[index]
            let noun = tokens[index + 1]
            guard let marked = Self.articles[article.normalized], article.isAdjacentToNext else { return nil }
            // Before a vowel or h, le and la elide to l', which is a separate rule.
            if marked.isDefinite && noun.startsWithVowelOrH { return nil }
            // "à la garçon" needs au, not "à le", so the contracted rule takes le and la after à and de.
            if marked.isDefinite, followsContractingPreposition(index, in: tokens) { return nil }
            // "je le porte": the tagger can't rule out a pronoun.
            if text.mayBePronoun[index] { return nil }
            if Self.superlativeMarkers.contains(noun.normalized) { return nil }
            // A word that can also be an adjective counts only when the tagger is sure it's
            // the noun: "une petit maison" and "la rouge" stay silent.
            if !lexicon.adjectiveLemmas(of: noun.normalized).isEmpty,
               !text.isNoun(index + 1, certainty: Self.tagCertainty) { return nil }
            return (index, marked)
        }
    }

    /// Whether the word at `index` follows à or de directly, which le and les contract with.
    func followsContractingPreposition(_ index: Int, in tokens: [Token]) -> Bool {
        guard index >= 1 else { return false }
        let preposition = tokens[index - 1]
        return ["à", "de"].contains(preposition.normalized) && preposition.isAdjacentToNext
    }

    /// The singular article that à or de takes before a consonant: au, à la, du or de la.
    private static func contractedArticle(_ preposition: String, _ gender: Gender) -> String {
        switch (preposition, gender) {
        case ("à", .masculine): "au"
        case ("à", .feminine): "à la"
        case (_, .masculine): "du"
        case (_, .feminine): "de la"
        }
    }

    /// Flags au, du, à la and de la before a known singular noun of the other gender:
    /// "au maison" → "à la maison", "de la pain" → "du pain".
    ///
    /// "à le" before a feminine noun is caught here too, as "à le maison" → "à la maison",
    /// since contracting it to au would still be wrong. Before a vowel or h the elision
    /// rule takes over, and the same skips as the plain gender rule apply.
    private func contractedGenderIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        var issues: [Issue] = []
        for index in tokens.indices.dropLast() {
            let article = tokens[index]
            let noun = tokens[index + 1]
            guard article.isAdjacentToNext else { continue }

            let first: Int
            let preposition: String
            let marked: Gender
            switch article.normalized {
            case "au", "du":
                (first, preposition, marked) = (index, article.normalized == "au" ? "à" : "de", .masculine)
            case "le", "la":
                guard followsContractingPreposition(index, in: tokens) else { continue }
                // "il essaie de la voir": la is a pronoun, and no article is there to fix.
                if text.mayBePronoun[index] { continue }
                (first, preposition, marked) = (index - 1, tokens[index - 1].normalized,
                                                article.normalized == "le" ? .masculine : .feminine)
            default:
                continue
            }

            let word = noun.normalized
            if noun.startsWithVowelOrH || Self.superlativeMarkers.contains(word) || lexicon.isInfinitive(word) { continue }
            // "à la mi-2009" is a fixed phrase, and "à la l'…" is a typo with no noun to judge.
            if word == "mi" || word.hasSuffix("'") { continue }
            // A capital inside a sentence is a name, unless it's a listed country.
            if noun.text.first?.isUppercase == true, places.countries[noun.text] == nil { continue }
            if !lexicon.adjectiveLemmas(of: word).isEmpty, !text.isNoun(index + 1, certainty: Self.tagCertainty) { continue }
            guard let gender = knownGender(of: noun), gender != marked else { continue }

            let expected = Self.contractedArticle(preposition, gender)
            issues.append(issue(
                .gender, .error, from: first, through: index + 1, in: tokens,
                replacement: matchingCase(of: tokens[first].text, expected) + article.gap + noun.text,
                explanation: explanations.render(.contractedGender, [
                    "noun": noun.text, "gender": gender.rawValue, "preposition": preposition, "article": expected
                ]),
                source: "Lexique · known noun"
            ))
        }
        return issues
    }

    // MARK: - Contractions

    /// Flags "à le", "à les", "de le" and "de les" before a noun or adjective.
    private func contractionIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        guard tokens.count >= 3 else { return issues }
        for index in 0..<(tokens.count - 2) {
            let preposition = tokens[index]
            let article = tokens[index + 1]
            let next = tokens[index + 2]
            let pair = preposition.normalized + " " + article.normalized
            guard let contraction = Self.contractions[pair],
                  preposition.isAdjacentToNext, article.isAdjacentToNext else { continue }
            // "de l'arbre" and "à l'hôtel" elide instead of contracting.
            if article.normalized == "le" && next.startsWithVowelOrH { continue }
            // "de le faire": le is a pronoun before an infinitive, and no contraction applies.
            let word = next.normalized
            // "à le maison" and "à le livres" need à la and aux, which the gender and number rules give.
            if article.normalized == "le",
               knownGender(of: next) == .feminine || isSurelyPlural(word) { continue }
            let isNominal = lexicon.noun(word) != nil || !lexicon.adjectiveLemmas(of: word).isEmpty
            // "à le petit-déjeuner": a hyphenated noun isn't an infinitive, though it ends like one.
            guard isNominal, !lexicon.isInfinitive(word) || word.contains("-") else { continue }
            // "j'ai trop de les devoirs" drops the article, which the word-choice list fixes;
            // contracting would give "trop des devoirs", which is still wrong.
            if index >= 2, Self.quantityWords.contains(tokens[index - 1].normalized),
               Self.avoirTenses[tokens[index - 2].normalized] != nil { continue }

            issues.append(issue(
                .contraction, .error, from: index, through: index + 1, in: tokens,
                replacement: matchingCase(of: preposition.text, contraction),
                explanation: explanations.render(.contraction, [
                    "preposition": preposition.normalized,
                    "article": article.normalized,
                    "contraction": contraction
                ]),
                source: "Contraction rule"
            ))
        }
        return issues
    }

    /// Words of quantity that take de alone: "beaucoup de livres", "trop de devoirs".
    private static let quantityWords: Set<String> = ["beaucoup", "trop", "assez", "tellement"]

    // MARK: - Elision

    /// Words that lose their last vowel before a vowel sound, with the form they take.
    private static let elisions: [String: String] = [
        "je": "j'", "me": "m'", "te": "t'", "se": "s'", "le": "l'", "la": "l'",
        "de": "d'", "ne": "n'", "que": "qu'"
    ]

    /// Words with a mute h, which elide like a vowel: l'homme, d'habitude. Any other h is
    /// left alone, since an aspirated h keeps the full word (le héros, je hais) and Lexique
    /// doesn't record which h is which.
    private static let muteHWords: Set<String> = [
        "homme", "hommes", "hôtel", "hôtels", "heure", "heures", "histoire", "histoires", "hiver",
        "hivers", "hôpital", "hôpitaux", "habitude", "habitudes", "herbe", "herbes", "huile", "horaire",
        "horaires", "humeur", "honneur", "hier", "habit", "habits", "hélicoptère", "héroïne", "hommage",
        "horizon", "horloge", "humain", "humains", "humour", "hygiène", "héritage", "harmonie", "hôte",
        "hôtesse", "huître", "huîtres", "humanité", "hypothèse"
    ]

    /// Verbs with a mute h, every form of which elides: j'habite, je m'habille.
    private static let muteHVerbs = ["habiter", "habiller", "hésiter", "hériter"]

    /// Words starting with a vowel that keep a whole word in front of them: le onze, que oui,
    /// la une (a newspaper's front page), and the sounds people make while thinking.
    private static let noElisionWords: Set<String> = [
        "onze", "onzième", "oui", "ouistiti", "ouate", "un", "une",
        "euh", "oh", "ah", "eh", "ouais", "ouf", "aïe", "oups"
    ]

    /// Words a pronoun such as le or la never stands before, so a vowel after them isn't
    /// the noun or verb that would make it elide.
    private static let notElidingAfterArticle: Set<String> = [
        "et", "ou", "où", "en", "au", "aux", "à", "il", "elle", "on", "ils", "elles", "eux",
        "avec", "après", "avant", "encore", "ainsi", "alors", "aussi", "ici", "enfin", "entre"
    ]

    /// Whether a word begins with a vowel sound that makes the word before it elide.
    private func takesElision(_ token: Token) -> Bool {
        let word = token.normalized
        if word.first == "h" {
            return Self.muteHWords.contains(word) || Self.muteHVerbs.contains { isForm(word, of: $0) }
        }
        // Only y itself and yeux elide: j'y vais, beaucoup d'yeux, but le yaourt.
        if word.first == "y" { return word == "y" || word == "yeux" }
        guard token.startsWithVowel, !Self.noElisionWords.contains(word) else { return false }
        // "de A à Z", "le ONU": letters and acronyms are read out, so they're left alone.
        return !token.text.allSatisfy(\.isUppercase)
    }

    /// Flags je, me, te, se, le, la, de, ne and que written whole before a vowel sound, as
    /// in "je aime" → "j'aime", "le ami" → "l'ami" and "que il" → "qu'il", and au and du
    /// before one, as in "au école" → "à l'école".
    ///
    /// Each word is judged only before what can follow it: je, me, te, se and ne before a
    /// verb, y or en; le and la before a noun, adjective or verb; de and que before any
    /// word Lexique knows. A capitalised word is left alone: a name after de keeps its first
    /// letter whole as often as not, and au before a country is the country rule's.
    private func elisionIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast() {
            let token = tokens[index]
            let next = tokens[index + 1]
            let word = token.normalized
            let nextWord = next.normalized
            guard token.isAdjacentToNext, takesElision(next) else { continue }
            // A capital inside a sentence is a name or a title, as Me for Maître.
            if token.text.first?.isUppercase == true, index > 0, !tokens[index - 1].endsClause { continue }
            // A name after de or que keeps its first letter whole as often as not: "de Ernest".
            if next.text.first?.isUppercase == true { continue }
            let isVerb = lexicon.isVerb(nextWord)
            let isNominal = lexicon.noun(nextWord) != nil || !lexicon.adjectiveLemmas(of: nextWord).isEmpty

            if word == "au" || word == "du" {
                guard isNominal,
                      lexicon.noun(nextWord)?.number != .plural else { continue }
                let fix = word == "au" ? "à l'" : "de l'"
                issues.append(issue(
                    .elision, .error, from: index, through: index + 1, in: tokens,
                    replacement: matchingCase(of: token.text, fix) + next.text,
                    explanation: explanations.render(.elisionContraction, ["word": word, "fix": fix + nextWord]),
                    source: "Elision rule"
                ))
                continue
            }

            // Si elides only before il and ils: "s'il", but "si elle", "si on".
            if word == "si" {
                guard ["il", "ils"].contains(nextWord) else { continue }
                issues.append(issue(
                    .elision, .error, from: index, through: index + 1, in: tokens,
                    replacement: matchingCase(of: token.text, "s'") + next.text,
                    explanation: explanations.render(.elision, ["word": word, "fix": "s'" + nextWord]),
                    source: "Elision rule"
                ))
                continue
            }

            guard let elided = Self.elisions[word] else { continue }
            // A single letter after these is a/à or y: "qu'à", "n'a", "il l'a", "j'y".
            if nextWord.count == 1, nextWord != "y" {
                let allowed = nextWord == "a" ? ["ne", "le", "la", "me", "te", "que"].contains(word) : word == "que"
                guard allowed else { continue }
            }
            switch word {
            case "je", "me", "te", "se", "ne":
                guard isVerb || ["y", "en"].contains(nextWord) else { continue }
                // "je me ai levé" needs être, not an elision; the auxiliary rule fixes it.
                if isReflexiveBeforeAvoir(at: index, in: tokens) { continue }
            case "le", "la":
                // "lui le expliquer" is the pronoun order's mistake: the word-choice list moves
                // le before lui, and the elision would then be wrong.
                if index > 0, tokens[index - 1].isAdjacentToNext, ["lui", "leur"].contains(tokens[index - 1].normalized) { continue }
                guard !Self.notElidingAfterArticle.contains(nextWord),
                      isVerb || isNominal || nextWord == "a" else { continue }
            default:
                guard lexicon.contains(nextWord) else { continue }
            }
            issues.append(issue(
                .elision, .error, from: index, through: index + 1, in: tokens,
                replacement: matchingCase(of: token.text, elided) + next.text,
                explanation: explanations.render(.elision, ["word": word, "fix": elided + nextWord]),
                source: "Elision rule"
            ))
        }
        return issues
    }

    // MARK: - The accent on à

    /// Nouns that take avoir where English uses "to be", as in "elle a faim".
    private static let avoirNouns: Set<String> = [
        "faim", "soif", "peur", "froid", "chaud", "raison", "tort", "besoin",
        "envie", "sommeil", "mal", "honte", "hâte"
    ]

    /// Flags a and à written for each other, in both directions.
    ///
    /// a, the verb avoir, is flagged where only the preposition fits: after a subject and
    /// its verb ("je vais a Paris"), after être and a participle ("il est allé a Paris"),
    /// between an adjective and an infinitive ("facile a faire"), after jusqu', and after
    /// dans. à is flagged where only avoir fits: right after il or on ("il à faim"), in
    /// "il y à", and after elle when a participle or an avoir noun follows ("elle à soif").
    ///
    /// Anywhere else either word can be right, as in "il a la maison" or "un cadeau pour
    /// elle à Noël", so the rule stays silent. On the UD French treebanks the new contexts
    /// raise no false alarm across 8,281 à and 3,211 a.
    private func accentIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        var issues: [Issue] = []
        for index in tokens.indices.dropFirst() {
            switch tokens[index].normalized {
            case "a": issues += missingAccentIssues(at: index, in: text)
            case "à": issues += extraAccentIssues(at: index, in: tokens)
            default: continue
            }
        }
        return issues
    }

    /// Flags the a at `index` when only the preposition à fits there.
    private func missingAccentIssues(at index: Int, in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        let previous = tokens[index - 1]
        guard previous.isAdjacentToNext else { return [] }
        let next = index + 1 < tokens.count && tokens[index].isAdjacentToNext ? tokens[index + 1] : nil

        if previous.normalized == "jusqu'" {
            return [accentIssue(from: index, through: index, in: tokens, explanation: .accentAfterJusqu)]
        } else if previous.normalized == "dans" {
            // Two prepositions can't share one noun, so à replaces dans rather than joining it.
            return [accentIssue(from: index - 1, through: index, in: tokens, explanation: .accentAfterDans)]
        } else if index >= 2, lexicon.isVerb(previous.normalized),
                  // "il y a", "il l'a", "il n'a": a pronoun or ne before a makes it avoir.
                  !Self.preverbalWords.contains(previous.normalized),
                  tokens[index - 2].isAdjacentToNext,
                  Self.subjectPronouns.contains(tokens[index - 2].normalized),
                  !isRelativeClauseSubject(tokens, before: index - 2) {
            return [accentIssue(
                from: index, through: index, in: tokens,
                explanation: .accentAfterVerb, ["verb": previous.text]
            )]
        } else if index >= 3, !lexicon.participles(previous.normalized).isEmpty,
                  tokens[index - 2].isAdjacentToNext,
                  Self.etreForms.contains(tokens[index - 2].normalized),
                  // "ce qui est arrivé a changé": the tagger sees a as avoir, helping changé.
                  !text.isHelperVerb(index, certainty: Self.tagCertainty) {
            return [accentIssue(
                from: index, through: index, in: tokens,
                explanation: .accentAfterVerb, ["verb": previous.text]
            )]
        } else if lexicon.isInfinitive(previous.normalized), completesConjugatedVerb(index - 1, in: tokens),
                  // "modifier a posteriori": Latin phrases keep a without an accent.
                  !Self.latinAfterA.contains(next?.normalized ?? "") {
            // "je voudrais aller a la plage": the infinitive belongs to voudrais, so it
            // can't be the subject of avoir the way it is in "voyager a changé ma vie".
            return [accentIssue(
                from: index, through: index, in: tokens,
                explanation: .accentAfterVerb, ["verb": previous.text]
            )]
        } else if let next, lexicon.isInfinitive(next.normalized),
                  !lexicon.adjectiveLemmas(of: previous.normalized).isEmpty,
                  // A noun or verb before a could be avoir's subject, as in "le chat a mangé",
                  // so a word that can be a noun counts only when the tagger leans adjective.
                  !lexicon.isVerb(previous.normalized),
                  lexicon.noun(previous.normalized) == nil || text.isAdjective(index - 1, certainty: Self.adjectiveLean) {
            return [accentIssue(
                from: index, through: index, in: tokens,
                explanation: .accentAfterAdjective, ["adjective": previous.text]
            )]
        }
        return []
    }

    /// Flags the à at `index` when only the verb avoir fits there.
    private func extraAccentIssues(at index: Int, in tokens: [Token]) -> [Issue] {
        let previous = tokens[index - 1]
        guard previous.isAdjacentToNext else { return [] }
        let next = index + 1 < tokens.count && tokens[index].isAdjacentToNext ? tokens[index + 1] : nil

        switch previous.normalized {
        case "il", "on":
            // Il and on are only ever subjects, and a preposition never follows a subject.
            return [graveIssue(at: index, in: tokens, explanation: .graveAfterSubject, ["subject": previous.text])]
        case "y" where index >= 2 && tokens[index - 2].normalized == "il" && tokens[index - 2].isAdjacentToNext:
            return [graveIssue(at: index, in: tokens, explanation: .graveInIlYA)]
        case "elle":
            // Elle can follow a preposition ("pour elle à Noël"), so only what comes next decides.
            guard let next, !lexicon.participles(next.normalized).isEmpty || Self.avoirNouns.contains(next.normalized) else {
                return []
            }
            return [graveIssue(at: index, in: tokens, explanation: .graveAfterSubject, ["subject": previous.text])]
        default:
            return []
        }
    }

    /// Words that end a negation between a verb and its infinitive, as in "je ne veux pas aller".
    private static let negationEndings: Set<String> = ["pas", "plus", "jamais"]

    /// Latin words that follow a written without an accent: a priori, a posteriori, a fortiori.
    private static let latinAfterA: Set<String> = ["priori", "posteriori", "fortiori", "contrario", "minima", "maxima"]

    /// Relative words that make the clause before them a subject, as in "ce dont il veut parler a".
    private static let relativeOpeners: Set<String> = ["qui", "dont", "où"]

    /// Whether the infinitive at `infinitive` completes a conjugated verb that has a
    /// subject pronoun, as in "je voudrais aller" or "il ne peut pas venir".
    ///
    /// An infinitive can be the subject of avoir ("voyager a changé ma vie"), but not
    /// one that already belongs to a conjugated verb. A relative clause is left out,
    /// since in "ce qu'il veut faire a changé" the whole clause is the subject.
    private func completesConjugatedVerb(_ infinitive: Int, in tokens: [Token]) -> Bool {
        var verb = infinitive - 1
        if verb >= 0, Self.negationEndings.contains(tokens[verb].normalized), tokens[verb].isAdjacentToNext {
            verb -= 1
        }
        guard verb >= 1, tokens[verb].isAdjacentToNext else { return false }
        let verbWord = tokens[verb].normalized
        guard !lexicon.conjugations(verbWord).isEmpty, !lexicon.isInfinitive(verbWord) else { return false }

        // Walk back past ne, y, en and object pronouns to the subject.
        var subject = verb - 1
        while subject >= 0, !Self.subjectPronouns.contains(tokens[subject].normalized),
              Self.preverbalWords.contains(tokens[subject].normalized), tokens[subject].isAdjacentToNext {
            subject -= 1
        }
        guard subject >= 0, tokens[subject].isAdjacentToNext,
              Self.subjectPronouns.contains(tokens[subject].normalized) else { return false }
        if subject >= 1, Self.relativeOpeners.contains(tokens[subject - 1].normalized) { return false }
        return !isRelativeClauseSubject(tokens, before: subject)
    }

    /// Builds an accent issue that replaces the à at `index` with a.
    private func graveIssue(
        at index: Int,
        in tokens: [Token],
        explanation key: ExplanationKey,
        _ values: [String: String] = [:]
    ) -> Issue {
        issue(
            .accent, .error, from: index, through: index, in: tokens,
            replacement: matchingCase(of: tokens[index].text, "a"),
            explanation: explanations.render(key, values),
            source: "Accent rule"
        )
    }

    /// Whether the subject at `subject` opens a relative clause, as in "ce qu'il dit a du sens"
    /// or "le livre qu'il lit a disparu", where the whole clause is the subject of avoir.
    ///
    /// After a verb, que starts a reported clause instead ("je pense qu'il va a Paris"),
    /// so the accent rule still applies there.
    private func isRelativeClauseSubject(_ tokens: [Token], before subject: Int) -> Bool {
        guard subject >= 1, ["que", "qu'"].contains(tokens[subject - 1].normalized) else { return false }
        // At the start of the text there is nothing to tell the two apart, so stay silent.
        guard subject >= 2 else { return true }
        let antecedent = tokens[subject - 2].normalized
        return Self.relativeAntecedents.contains(antecedent) || lexicon.noun(antecedent) != nil
    }

    /// Builds an accent issue that replaces tokens `first` through `last` with à.
    private func accentIssue(
        from first: Int,
        through last: Int,
        in tokens: [Token],
        explanation key: ExplanationKey,
        _ values: [String: String] = [:]
    ) -> Issue {
        issue(
            .accent, .error, from: first, through: last, in: tokens,
            replacement: matchingCase(of: tokens[first].text, "à"),
            explanation: explanations.render(key, values),
            source: "Accent rule"
        )
    }

    // MARK: - Être or avoir

    /// Verbs that always take être in the compound past. Verbs that also take avoir with an
    /// object (sortir, monter, descendre, rentrer, passer, retourner, entrer) are left out,
    /// since "j'ai sorti la poubelle" is correct French.
    private static let etreVerbs: Set<String> = [
        "aller", "venir", "revenir", "devenir", "parvenir", "intervenir", "survenir",
        "arriver", "partir", "repartir", "naître", "mourir", "rester", "tomber", "retomber", "décéder"
    ]

    /// Verbs that take être or avoir depending on whether an object follows.
    private static let eitherAuxiliaryVerbs: Set<String> = [
        "sortir", "ressortir", "monter", "remonter", "descendre", "redescendre",
        "rentrer", "passer", "repasser", "retourner", "entrer"
    ]

    /// Each present and imperfect form of avoir, with its tense code. The être that replaces
    /// it takes that tense and the subject's person, so "ils a allé" becomes "ils sont allés".
    private static let avoirTenses: [String: String] = [
        "ai": "ip", "as": "ip", "a": "ip", "avons": "ip", "avez": "ip", "ont": "ip",
        "avais": "ii", "avait": "ii", "avions": "ii", "aviez": "ii", "avaient": "ii"
    ]

    /// The person and number code each subject pronoun takes, as in "ip1s" for je.
    private static let subjectPersons: [String: String] = [
        "je": "1s", "j'": "1s", "tu": "2s", "il": "3s", "elle": "3s", "on": "3s",
        "nous": "1p", "vous": "2p", "ils": "3p", "elles": "3p"
    ]

    /// Subjects that settle a participle's gender and number after être. Je, tu, on and vous
    /// don't, so the learner's own form is kept for them.
    private static let subjectAgreement: [String: (gender: Gender, number: GrammaticalNumber)] = [
        "il": (.masculine, .singular), "elle": (.feminine, .singular),
        "ils": (.masculine, .plural), "elles": (.feminine, .plural), "nous": (.masculine, .plural)
    ]

    /// Flags avoir with a verb that takes être ("j'ai allé" → "je suis allé"), and a past
    /// participle that agrees with the subject after avoir ("il a mangée" → "mangé").
    ///
    /// Only a subject pronoun directly followed by avoir and the participle is judged, so an
    /// object pronoun in between ("il l'a mangée") or ne ("il n'a pas") keeps the rule silent.
    private func auxiliaryIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        var issues: [Issue] = []
        guard tokens.count >= 3 else { return issues }
        for index in 0..<(tokens.count - 2) {
            let subject = tokens[index]
            let auxiliary = tokens[index + 1]
            let participle = tokens[index + 2]
            guard Self.subjectPronouns.contains(subject.normalized),
                  subject.isAdjacentToNext, auxiliary.isAdjacentToNext,
                  !isCoordinated(tokens, subjectAt: index),
                  // "vous nous avez vus": nous is the object, and the participle agrees with it.
                  index == 0 || !tokens[index - 1].isAdjacentToNext
                    || !Self.subjectPronouns.contains(tokens[index - 1].normalized),
                  let tense = Self.avoirTenses[auxiliary.normalized],
                  let person = Self.subjectPersons[subject.normalized],
                  // "la mairie nous a consultés": a, not avons, so nous is the object, not the
                  // subject, and the participle agrees with it. Nous and vous are judged as
                  // subjects only when avoir agrees with them; "ils a allé" is still checked.
                  !(["nous", "vous"].contains(subject.normalized)
                    && lexicon.conjugate("avoir", tense + person) != auxiliary.normalized),
                  let etre = lexicon.conjugate("être", tense + person),
                  // "la pomme qu'il a mangée": the participle agrees with the object before it.
                  index == 0 || !["que", "qu'"].contains(tokens[index - 1].normalized) else { continue }
            let readings = lexicon.participles(participle.normalized)
            guard let verb = readings.first?.verb, readings.allSatisfy({ $0.verb == verb }),
                  !Self.eitherAuxiliaryVerbs.contains(verb) || movesWithoutObject(verb, participleAt: index + 2, in: tokens)
            else { continue }

            if Self.etreVerbs.contains(verb) || Self.eitherAuxiliaryVerbs.contains(verb) {
                var agreed = participle.text
                if let agreement = Self.subjectAgreement[subject.normalized],
                   let form = lexicon.participle(of: verb, gender: agreement.gender, number: agreement.number) {
                    agreed = form
                }
                // "j'ai" becomes "je suis": the subject loses its elision.
                let isElided = subject.normalized == "j'"
                let subjectText = isElided ? matchingCase(of: subject.text, "je") : subject.text
                let replacement = subjectText + (isElided ? " " : subject.gap) + etre + auxiliary.gap + agreed
                issues.append(issue(
                    .auxiliary, .error, from: index, through: index + 2, in: tokens,
                    replacement: replacement,
                    explanation: explanations.render(.auxiliaryChoice, ["verb": verb, "fix": replacement.lowercased()]),
                    source: "Auxiliary rule · Lexique"
                ))
            } else if readings.allSatisfy({ $0.gender == .feminine || $0.number == .plural }),
                      // "elle a vue sur la mer": vue is a noun there, not a participle. A form
                      // that is also a noun counts only when the tagger is sure avoir is the
                      // helper and an object follows: "elle a prise une photo".
                      lexicon.noun(participle.normalized) == nil || isPastTenseWithObject(text, avoirAt: index + 1),
                      let base = lexicon.participle(of: verb, gender: .masculine, number: .singular),
                      base != participle.normalized {
                issues.append(issue(
                    .participle, .error, from: index + 2, through: index + 2, in: tokens,
                    replacement: matchingCase(of: participle.text, base),
                    explanation: explanations.render(.participleWithAvoir, ["fix": base]),
                    source: "Participle rule · Lexique"
                ))
            }
        }
        return issues
    }

    /// Words after rentrer, sortir and the like that show a movement with no object, so the
    /// verb takes être: "j'ai rentré travailler" → "je suis rentré travailler".
    private static let movementFollowers: Set<String> = ["à", "au", "aux", "chez", "en", "dans", "tard", "tôt", "hier", "vers", "avec"]

    /// Whether the either-helper verb at `index` is used for a movement, with no object:
    /// followed by an infinitive, a place word such as à or chez, or the end of the clause.
    /// Passer is left out, since "j'ai passé" alone usually lost its object ("une heure").
    private func movesWithoutObject(_ verb: String, participleAt index: Int, in tokens: [Token]) -> Bool {
        guard !["passer", "repasser"].contains(verb) else { return false }
        let participle = tokens[index]
        if participle.endsClause || index + 1 == tokens.count { return true }
        guard participle.isAdjacentToNext else { return false }
        let next = tokens[index + 1].normalized
        // "J'ai monté avec soin les meubles" and "j'ai rentré hier la voiture": an object can
        // still come after an adverb or a place phrase, and then avoir is right.
        if Self.movementFollowers.contains(next) { return !objectFollows(after: index + 1, in: tokens) }
        return lexicon.isInfinitive(next) && lexicon.noun(next) == nil
    }

    /// Words that start a place or manner phrase, so a determiner right after them belongs
    /// to that phrase ("à la maison"), not to an object.
    private static let phraseStarters: Set<String> = [
        "à", "au", "aux", "chez", "en", "dans", "vers", "avec", "sur", "sous", "de", "d'",
        "pour", "par", "près", "après", "avant", "depuis", "pendant", "contre", "entre",
        "derrière", "devant", "jusqu'à"
    ]

    /// Whether the clause, from the word at `start` (an adverb or a place word after the
    /// participle), goes on to a direct object: a determiner that doesn't follow a
    /// preposition and doesn't name a time. "hier la voiture" and "avec soin les meubles"
    /// have one; "à la maison" and "tard le soir" don't.
    private func objectFollows(after start: Int, in tokens: [Token]) -> Bool {
        var position = start
        while position < tokens.count {
            let word = tokens[position].normalized
            if position > start, Self.determiners[word] != nil, !["au", "aux"].contains(word),
               !Self.phraseStarters.contains(tokens[position - 1].normalized),
               !(position + 1 < tokens.count && Self.timeWords.contains(tokens[position + 1].normalized)) {
                return true
            }
            if tokens[position].endsClause || !tokens[position].isAdjacentToNext { return false }
            position += 1
        }
        return false
    }

    // MARK: - Avoir written as être, a missing helper, an article before a participle

    /// Verbs that never take a direct object, so être + their participle can't be a
    /// passive: "je suis couru" is always "j'ai couru".
    private static let intransitiveAvoirVerbs: Set<String> = [
        "courir", "dormir", "marcher", "travailler", "nager", "voyager", "dîner", "déjeuner",
        "pleurer", "rire", "sourire", "skier", "bavarder", "grandir", "vieillir", "exister",
        "briller", "durer", "coûter", "sembler", "paraître", "pleuvoir", "neiger", "plaire"
    ]

    /// Words after a determiner that name a time, so "il est payé le vendredi" stays a passive.
    private static let timeWords: Set<String> = [
        "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche", "matin", "soir",
        "week-end", "jour", "semaine", "mois", "an", "année", "lendemain", "midi"
    ]

    /// Nouns that make an expression with avoir, so a subject straight before one has lost it:
    /// "je besoin de" → "j'ai besoin de".
    private static let avoirExpressionNouns: Set<String> = [
        "besoin", "faim", "soif", "peur", "envie", "sommeil", "hâte", "raison", "tort"
    ]

    /// Words after a participle that show an action, so the missing helper is avoir:
    /// "il joué au basket", "il joué vraiment bien".
    private static let actionComplements: Set<String> = [
        "à", "au", "aux", "avec", "en", "de", "d'", "bien", "mal", "vraiment", "beaucoup", "déjà"
    ]

    /// The present of avoir for each subject's person, as "ip1s".
    private func avoirForm(for subject: String) -> String? {
        guard let person = Self.subjectPersons[subject] else { return nil }
        return lexicon.conjugate("avoir", "ip" + person)
    }

    /// Joins a subject and a helper verb, eliding je before avoir: "je" + "ai" → "j'ai".
    private func subjectAndHelper(_ subject: Token, _ helper: String) -> String {
        let isJe = ["je", "j'"].contains(subject.normalized)
        if isJe, let first = helper.first, "aeéèêiouh".contains(first) {
            return matchingCase(of: subject.text, "j'") + helper
        }
        let pronoun = subject.normalized == "j'" ? matchingCase(of: subject.text, "je") : subject.text
        return pronoun + " " + helper
    }

    /// Whether the subject at `index` really opens its clause: not coordinated ("toi et
    /// moi"), and not an object after another subject pronoun ("vous nous avez vus").
    private func opensClause(_ tokens: [Token], subjectAt index: Int) -> Bool {
        guard !isCoordinated(tokens, subjectAt: index) else { return false }
        return index == 0 || !tokens[index - 1].isAdjacentToNext
            || !Self.subjectPronouns.contains(tokens[index - 1].normalized)
    }

    /// The one verb a past participle belongs to, or `nil` when Lexique gives none or several.
    private func participleVerb(_ form: String) -> String? {
        let readings = lexicon.participles(form)
        guard let verb = readings.first?.verb, readings.allSatisfy({ $0.verb == verb }) else { return nil }
        return verb
    }

    /// Flags être written for avoir: "je suis regardé la télévision" → "j'ai regardé".
    ///
    /// Être + participle is often right, as a passive or a state ("je suis invité", "elle est
    /// fatiguée"), so only two cases are flagged: an object follows the participle, which a
    /// passive can't have, or the verb never takes an object at all ("je suis couru").
    private func etreForAvoirIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        guard tokens.count >= 3 else { return issues }
        for index in 0..<(tokens.count - 2) {
            let subject = tokens[index], etre = tokens[index + 1], participle = tokens[index + 2]
            guard Self.subjectPronouns.contains(subject.normalized),
                  subject.isAdjacentToNext, etre.isAdjacentToNext,
                  opensClause(tokens, subjectAt: index),
                  let avoir = Self.etreToAvoir[etre.normalized],
                  let verb = participleVerb(participle.normalized),
                  !Self.etreVerbs.contains(verb), !Self.eitherAuxiliaryVerbs.contains(verb) else { continue }

            var hasObject = false
            if index + 3 < tokens.count, participle.isAdjacentToNext, Self.determiners[tokens[index + 3].normalized] != nil {
                let after = index + 4 < tokens.count ? tokens[index + 4].normalized : ""
                hasObject = !Self.timeWords.contains(after)
            }
            guard hasObject || Self.intransitiveAvoirVerbs.contains(verb) else { continue }

            let base = lexicon.participle(of: verb, gender: .masculine, number: .singular) ?? participle.normalized
            let fix = subjectAndHelper(subject, avoir) + " " + matchingCase(of: participle.text, base)
            issues.append(issue(
                .auxiliary, .error, from: index, through: index + 2, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "\(verb.capitalized) takes avoir in the past, not être.", "fix": fix.lowercased()
                ]),
                source: "Auxiliary rule · Lexique"
            ))
        }
        return issues
    }

    /// Flags a subject followed straight by a past participle, with no helper verb between:
    /// "il joué au basket" → "il a joué".
    ///
    /// A participle that is also an adjective ("il fatigué") may want être instead, so it
    /// gets a fix only when what follows shows an action; otherwise the learner is asked.
    private func missingHelperIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        guard tokens.count >= 2 else { return issues }
        for index in 0..<(tokens.count - 1) {
            let subject = tokens[index], participle = tokens[index + 1]
            let form = participle.normalized
            guard Self.subjectPronouns.contains(subject.normalized), subject.isAdjacentToNext,
                  opensClause(tokens, subjectAt: index),
                  lexicon.conjugations(form).isEmpty, lexicon.noun(form) == nil,
                  let verb = participleVerb(form),
                  !Self.eitherAuxiliaryVerbs.contains(verb) else { continue }

            let isAdjective = !lexicon.adjectiveLemmas(of: form).isEmpty
            let next = index + 2 < tokens.count && participle.isAdjacentToNext ? tokens[index + 2].normalized : nil
            let showsAction = next.map { Self.actionComplements.contains($0) || Self.determiners[$0] != nil } ?? false

            if Self.etreVerbs.contains(verb) {
                guard let person = Self.subjectPersons[subject.normalized],
                      let etre = lexicon.conjugate("être", "ip" + person) else { continue }
                let fix = subjectAndHelper(subject, etre) + " " + participle.text
                issues.append(issue(
                    .auxiliary, .error, from: index, through: index + 1, in: tokens,
                    replacement: fix,
                    explanation: explanations.render(.wordChoice, [
                        "note": "The past needs a helper verb, and \(verb) takes être.", "fix": fix.lowercased()
                    ]),
                    source: "Auxiliary rule · Lexique"
                ))
            } else if !isAdjective || showsAction, let avoir = avoirForm(for: subject.normalized) {
                let fix = subjectAndHelper(subject, avoir) + " " + participle.text
                issues.append(issue(
                    .auxiliary, .error, from: index, through: index + 1, in: tokens,
                    replacement: fix,
                    explanation: explanations.render(.wordChoice, [
                        "note": "The past needs a helper verb before the participle.", "fix": fix.lowercased()
                    ]),
                    source: "Auxiliary rule · Lexique"
                ))
            } else if let avoir = avoirForm(for: subject.normalized),
                      let person = Self.subjectPersons[subject.normalized],
                      let etre = lexicon.conjugate("être", "ip" + person) {
                let withAvoir = subjectAndHelper(subject, avoir) + " " + participle.text
                let withEtre = subjectAndHelper(subject, etre) + " " + participle.text
                issues.append(issue(
                    .auxiliary, .warning, from: index, through: index + 1, in: tokens,
                    replacement: nil,
                    explanation: explanations.render(.wordChoice, [
                        "note": "A verb is missing between \(subject.normalized) and \(participle.text).",
                        "fix": withAvoir.lowercased() + " (an action) or " + withEtre.lowercased() + " (a state)"
                    ]),
                    source: "Auxiliary rule · Lexique"
                ))
            }
        }
        return issues
    }

    /// Flags a subject followed straight by a noun from an avoir expression: "je besoin de"
    /// → "j'ai besoin de", "tu faim" → "tu as faim".
    private func missingAvoirIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        guard tokens.count >= 2 else { return issues }
        for index in 0..<(tokens.count - 1) {
            let subject = tokens[index], noun = tokens[index + 1]
            guard Self.subjectPronouns.contains(subject.normalized), subject.isAdjacentToNext,
                  opensClause(tokens, subjectAt: index),
                  Self.avoirExpressionNouns.contains(noun.normalized),
                  let avoir = avoirForm(for: subject.normalized) else { continue }
            let fix = subjectAndHelper(subject, avoir) + " " + noun.text
            issues.append(issue(
                .avoirExpression, .error, from: index, through: index + 1, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "\(noun.normalized.capitalized) goes with avoir, and the verb is missing.", "fix": fix.lowercased()
                ]),
                source: "Word-choice rule"
            ))
        }
        return issues
    }

    /// Flags an article between avoir and a past participle: "nous avons le dîné" →
    /// "nous avons dîné". The participle is the verb, so nothing goes between.
    ///
    /// Only forms that are participles and nothing else count, so "il a l'air" and
    /// "j'ai le reçu" stay correct.
    private func articleBeforeParticipleIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        guard tokens.count >= 3 else { return issues }
        for index in 0..<(tokens.count - 2) {
            let avoir = tokens[index], article = tokens[index + 1], participle = tokens[index + 2]
            let form = participle.normalized
            guard Self.avoirTenses[avoir.normalized] != nil, avoir.isAdjacentToNext, article.isAdjacentToNext,
                  ["le", "la", "les", "l'", "un", "une"].contains(article.normalized),
                  participleVerb(form) != nil, lexicon.conjugations(form).isEmpty,
                  lexicon.noun(form) == nil, lexicon.adjectiveLemmas(of: form).isEmpty else { continue }
            let fix = avoir.text + " " + participle.text
            issues.append(issue(
                .participle, .error, from: index, through: index + 2, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "In the past, the participle follows avoir directly, with no article.", "fix": fix.lowercased()
                ]),
                source: "Participle rule · Lexique"
            ))
        }
        return issues
    }


    /// Words Lexique lists as verb forms that are never the verb straight after avoir.
    private static let notVerbAfterAvoir: Set<String> = ["entre", "puis", "soit"]

    /// Flags a present-tense form or an infinitive straight after avoir, where the past
    /// participle belongs: "j'ai dors" → "j'ai dormi", "j'ai manger" → "j'ai mangé".
    ///
    /// Only a subject pronoun directly followed by avoir and the word is judged. The word
    /// must be a form of one verb and nothing else: no noun (an infinitive aside), adjective or
    /// participle reading,
    /// so "j'ai faim", "il a cours" and "elle a vue" stay silent. An infinitive may also be a
    /// noun ("manger"), and still counts. The learner's verb is kept.
    private func participleAfterAvoirIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        guard tokens.count >= 3 else { return issues }
        for index in 0..<(tokens.count - 2) {
            let subject = tokens[index]
            let auxiliary = tokens[index + 1]
            let form = tokens[index + 2]
            guard Self.subjectPronouns.contains(subject.normalized),
                  subject.isAdjacentToNext, auxiliary.isAdjacentToNext,
                  Self.avoirTenses[auxiliary.normalized] != nil,
                  !isCoordinated(tokens, subjectAt: index),
                  // "vous nous avez vus": nous is the object here, not the subject.
                  index == 0 || !tokens[index - 1].isAdjacentToNext
                    || !Self.subjectPronouns.contains(tokens[index - 1].normalized),
                  // "la pomme qu'il a mange": a relative clause, which this rule leaves alone.
                  index == 0 || !["que", "qu'"].contains(tokens[index - 1].normalized),
                  form.text.first?.isLowercase == true,
                  !Self.preverbalWords.contains(form.normalized),
                  !Self.notVerbAfterAvoir.contains(form.normalized),
                  !form.normalized.hasSuffix("'"),
                  lexicon.participles(form.normalized).isEmpty,
                  lexicon.adjectiveLemmas(of: form.normalized).isEmpty else { continue }

            let verb: String
            if lexicon.isInfinitive(form.normalized) {
                // "manger" is also a noun, so an infinitive may keep a noun reading, unless
                // de or à follows: "j'ai souvenir de" is the noun.
                if lexicon.noun(form.normalized) != nil {
                    let next = index + 3 < tokens.count ? tokens[index + 3].normalized : ""
                    guard !["de", "d'", "à", "au", "aux"].contains(next) else { continue }
                }
                verb = form.normalized
            } else {
                let readings = lexicon.conjugations(form.normalized)
                guard lexicon.noun(form.normalized) == nil,
                      let first = readings.first, readings.allSatisfy({ $0.verb == first.verb }) else { continue }
                verb = first.verb
            }
            guard let participle = lexicon.participle(of: verb, gender: .masculine, number: .singular),
                  participle != form.normalized else { continue }
            issues.append(issue(
                .participle, .error, from: index + 2, through: index + 2, in: tokens,
                replacement: matchingCase(of: form.text, participle),
                explanation: explanations.render(.participleAfterAvoir, ["verb": verb, "fix": participle]),
                source: "Participle rule · Lexique"
            ))
        }
        return issues
    }

    /// Whether avoir at `index` is surely a helper verb whose participle is followed by a
    /// determiner, as in "il a faite ses devoirs".
    private func isPastTenseWithObject(_ text: TaggedText, avoirAt index: Int) -> Bool {
        let tokens = text.tokens
        guard text.isHelperVerb(index, certainty: Self.tagCertainty),
              index + 2 < tokens.count, tokens[index + 1].isAdjacentToNext else { return false }
        return Self.determiners[tokens[index + 2].normalized] != nil
    }

    // MARK: - Hyphenated words

    /// Function words that open a phrase written as separate words, never hyphenated:
    /// "parce que", "beaucoup de", "il y a". The system spellchecker accepts "parce-que"
    /// because each part is a word, so this list names the heads a hyphen can't follow.
    private static let neverHyphenatedHeads: Set<String> = [
        "parce", "comme", "beaucoup", "peu", "trop", "assez", "que", "qui", "de", "du", "des", "le", "les",
        "et", "ou", "mais", "je", "tu", "il", "elle", "nous", "vous", "ils", "elles",
        "mon", "ma", "mes", "ton", "ta", "tes", "son", "sa", "ses", "notre", "votre", "nos", "vos", "leurs",
        "cette", "ces"
    ]

    /// Endings that make a hyphen right after such a head: "nous-mêmes", "de-ci de-là".
    private static let hyphenEndings: Set<String> = ["même", "mêmes", "ci", "là"]

    /// Flags a hyphen between words that are written apart: "parce-que" → "parce que",
    /// "beaucoup-de" → "beaucoup de", "il-y-a" → "il y a".
    ///
    /// The word is judged only when its first part is a word that never takes a hyphen, the
    /// lexicon doesn't list the whole word, and it has two or three parts. Real hyphenated
    /// words such as "peut-être", "dit-on", "est-ce", "grand-mère" and "après-midi" never
    /// start with one of those words, and "nous-mêmes" or "de-ci de-là" are left out by
    /// their endings.
    private func hyphenatedWordIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for (index, token) in tokens.enumerated() where token.text.contains("-") {
            let parts = token.text.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
            guard (2...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty }),
                  Self.neverHyphenatedHeads.contains(parts[0].lowercased()),
                  !Self.hyphenEndings.contains(parts[parts.count - 1].lowercased()),
                  !lexicon.contains(token.normalized) else { continue }
            let fix = parts.joined(separator: " ")
            issues.append(issue(
                .spelling, .error, from: index, through: index, in: tokens,
                replacement: fix,
                explanation: explanations.render(.hyphenatedWords, ["word": token.text, "fix": fix.lowercased()]),
                source: "Hyphen rule"
            ))
        }
        return issues
    }

    // MARK: - Two determiners in a row

    /// Articles and demonstratives that open a noun phrase.
    private static let articleLikeDeterminers: Set<String> = [
        "le", "la", "les", "l'", "un", "une", "des", "du", "au", "aux", "ce", "cet", "cette", "ces"
    ]

    /// Possessives that always open a noun phrase. Ton and son are left out, as the nouns
    /// "le ton" and "au son" are correct.
    private static let possessiveDeterminers: Set<String> = [
        "mon", "ma", "mes", "ta", "tes", "sa", "ses", "notre", "votre", "nos", "vos", "leurs"
    ]

    /// Flags two different determiners side by side, which is never French: "mon l'ami",
    /// "le mon ami" and "un la maison".
    ///
    /// An article beside a possessive is dropped, since the possessive is what the learner
    /// meant. Two articles name no fix, because either could be the one intended. Pairs that
    /// are correct are left out: "l'un" and "l'une", "un des" and "une des", "plusieurs des",
    /// and a pronoun le or la before leur.
    private func doubleDeterminerIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        var issues: [Issue] = []
        for index in tokens.indices.dropLast() {
            let first = tokens[index]
            let second = tokens[index + 1]
            let firstWord = first.normalized
            let secondWord = second.normalized
            guard first.isAdjacentToNext, firstWord != secondWord,
                  first.text.first?.isLowercase == true || index == 0 || tokens[index - 1].endsClause,
                  second.text.first?.isLowercase == true else { continue }
            let firstIsArticle = Self.articleLikeDeterminers.contains(firstWord)
            let firstIsPossessive = Self.possessiveDeterminers.contains(firstWord)
            // Du, des, au and aux after an article are already handled by the article rule.
            let secondIsArticle = Self.articleLikeDeterminers.contains(secondWord)
                && !["un", "une", "ce", "du", "des", "au", "aux"].contains(secondWord)
            let secondIsPossessive = Self.possessiveDeterminers.contains(secondWord)
            guard (firstIsArticle || firstIsPossessive), (secondIsArticle || secondIsPossessive),
                  // "un des" and "une des" are correct: one of the.
                  !(["un", "une"].contains(firstWord) && secondWord == "des"),
                  // Ce can be the pronoun before a pronoun: "ce le".
                  !(firstWord == "ce" && ["le", "la", "les", "l'"].contains(secondWord)),
                  // A pronoun before an article or possessive is not a determiner: "il le lui dit".
                  !(["le", "la", "les", "l'"].contains(firstWord) && text.mayBePronoun[index]) else { continue }

            if firstIsArticle && secondIsPossessive {
                // "le mon ami" → "mon ami": drop the article, keep the possessive.
                issues.append(issue(
                    .article, .error, from: index, through: index + 1, in: tokens,
                    replacement: matchingCase(of: first.text, second.text),
                    explanation: explanations.render(.doubleDeterminerDrop, ["drop": firstWord, "keep": secondWord]),
                    source: "Determiner rule"
                ))
            } else if firstIsPossessive && secondIsArticle {
                // "mon l'ami" → "mon ami": drop the article. An elided one leaves a space behind.
                let separator = secondWord.hasSuffix("'") ? " " : ""
                issues.append(issue(
                    .article, .error, from: index, through: index + 1, in: tokens,
                    replacement: first.text + separator,
                    explanation: explanations.render(.doubleDeterminerDrop, ["drop": secondWord, "keep": firstWord]),
                    source: "Determiner rule"
                ))
            } else if firstIsArticle && secondIsArticle {
                // "un la maison": either could be meant, so no fix is offered.
                guard !(firstWord == "l'" && ["un", "une"].contains(secondWord)) else { continue }
                issues.append(issue(
                    .article, .error, from: index, through: index + 1, in: tokens,
                    replacement: nil,
                    explanation: explanations.render(.doubleDeterminer, ["first": firstWord, "second": secondWord]),
                    source: "Determiner rule"
                ))
            }
        }
        return issues
    }

    // MARK: - Quantity and des after a past participle

    /// Expressions of quantity that take de, not des, before a noun in general.
    private static let quantityBeforeDes: Set<String> = ["beaucoup", "peu", "trop", "assez", "tant", "autant"]

    /// Verbs that take de themselves, so "il a parlé beaucoup des vacances" is correct: des is
    /// de and les, and beaucoup only says how much.
    private static let verbsTakingDe: Set<String> = [
        "parler", "rêver", "profiter", "dépendre", "discuter", "jouer", "abuser", "manquer", "vivre",
        "souffrir", "douter", "plaindre", "occuper", "témoigner", "disposer", "bénéficier", "hériter",
        "mourir", "rire", "moquer", "traiter", "souvenir", "servir", "user", "médire", "causer",
        "entendre", "dire", "écrire", "penser", "répondre", "remercier", "changer"
    ]

    /// Words after the noun that show des means "of the" a particular group: "beaucoup des
    /// gens que je connais".
    private static let groupComplements: Set<String> = [
        "que", "qu'", "qui", "dont", "de", "d'", "du", "parmi", "à", "chez", "en"
    ]

    /// Flags des after a quantity word that follows a past participle with avoir, where de
    /// belongs: "j'ai perdu beaucoup des photos" → "j'ai perdu beaucoup de photos".
    ///
    /// The word-choice list already catches des right after avoir ("j'ai beaucoup des photos").
    /// Here a participle comes between, so the rule is a warning: it stays quiet for verbs that
    /// take de themselves ("il a parlé beaucoup des vacances") and for a noun followed by what
    /// points to a particular group, such as que, qui, dont or de.
    private func quantityDesAfterParticipleIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices where index >= 2 && index + 2 < tokens.count {
            let quantity = tokens[index]
            let des = tokens[index + 1]
            let noun = tokens[index + 2]
            guard Self.quantityBeforeDes.contains(quantity.normalized), des.normalized == "des",
                  Self.avoirTenses[tokens[index - 2].normalized] != nil,
                  tokens[index - 2].isAdjacentToNext, tokens[index - 1].isAdjacentToNext,
                  quantity.isAdjacentToNext, des.isAdjacentToNext,
                  let verb = lexicon.participles(tokens[index - 1].normalized).first?.verb,
                  lexicon.participles(tokens[index - 1].normalized).allSatisfy({ $0.verb == verb }),
                  !Self.verbsTakingDe.contains(verb),
                  noun.text.first?.isLowercase == true,
                  lexicon.noun(noun.normalized) != nil,
                  // De before a vowel elides ("d'amis"), but an h may or may not allow it, so the rule stays silent.
                  noun.normalized.first != "h",
                  !["autres", "uns", "unes", "mêmes"].contains(noun.normalized) else { continue }
            // A complement after the noun points to a particular group, where des is correct.
            var next = index + 3
            if noun.isAdjacentToNext, next < tokens.count, !lexicon.adjectiveLemmas(of: tokens[next].normalized).isEmpty {
                next += 1
            }
            if noun.isAdjacentToNext, next < tokens.count, Self.groupComplements.contains(tokens[next].normalized) { continue }
            // "des amis" becomes "d'amis", and "des photos" becomes "de photos".
            let elides = noun.startsWithVowel
            issues.append(issue(
                .article, .warning, from: index + 1, through: elides ? index + 2 : index + 1, in: tokens,
                replacement: elides ? "d'" + noun.text : "de",
                explanation: explanations.render(.quantityDe, ["quantity": quantity.normalized]),
                source: "Quantity rule"
            ))
        }
        return issues
    }

    // MARK: - A verb form after être

    /// Adverbs that can stand between être and what follows it.
    private static let adverbsAfterEtre: Set<String> = ["pas", "jamais", "plus", "déjà", "vraiment", "encore", "toujours"]

    /// Flags a bare verb form straight after être, where an adjective, a past participle or a
    /// noun belongs: "je suis aller" → "je suis allé", "il n'était pas marche", "je suis travailler".
    ///
    /// A verb of movement after être is read as a past participle and fixed. Anything else
    /// names no fix, since the learner may mean en train de, a participle or another verb,
    /// and it is only a warning. The subject must be a pronoun other than ce, so "c'est
    /// partir" and "Partir, c'est mourir" stay correct. The word must be one verb's form and
    /// nothing else: no participle, adjective or noun reading, so "il est fort", "elle est
    /// pilote" and "il est parti" stay silent.
    private func verbFormAfterEtreIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        var issues: [Issue] = []
        for index in tokens.indices where Self.etreForms.contains(tokens[index].normalized) {
            guard index >= 1, tokens[index].isAdjacentToNext, tokens[index - 1].isAdjacentToNext else { continue }
            var subject = index - 1
            if ["ne", "n'"].contains(tokens[subject].normalized) {
                subject -= 1
                guard subject >= 0, tokens[subject].isAdjacentToNext else { continue }
            }
            guard Self.subjectPronouns.contains(tokens[subject].normalized),
                  !isCoordinated(tokens, subjectAt: subject),
                  subject == 0 || !["que", "qu'"].contains(tokens[subject - 1].normalized) else { continue }

            var formIndex = index + 1
            if formIndex < tokens.count, Self.adverbsAfterEtre.contains(tokens[formIndex].normalized), tokens[formIndex].isAdjacentToNext {
                formIndex += 1
            }
            guard formIndex < tokens.count else { continue }
            let form = tokens[formIndex]
            guard form.text.first?.isLowercase == true,
                  !Self.preverbalWords.contains(form.normalized), !Self.notVerbAfterAvoir.contains(form.normalized),
                  !form.normalized.hasSuffix("'"), !form.normalized.contains("-"),
                  lexicon.participles(form.normalized).isEmpty,
                  lexicon.adjectiveLemmas(of: form.normalized).isEmpty else { continue }
            let verb: String
            if lexicon.isInfinitive(form.normalized) {
                if lexicon.noun(form.normalized) != nil, (text.verbProbability[formIndex] ?? 0) < Self.tagCertainty { continue }
                verb = form.normalized
            } else {
                let readings = lexicon.conjugations(form.normalized)
                guard let first = readings.first, readings.allSatisfy({ $0.verb == first.verb }) else { continue }
                // A noun reading ("marche") counts only when the tagger is sure it is the verb here.
                if lexicon.noun(form.normalized) != nil, (text.verbProbability[formIndex] ?? 0) < Self.tagCertainty { continue }
                verb = first.verb
            }
            guard verb != "être", verb != "avoir" else { continue }

            if lexicon.isInfinitive(form.normalized), Self.etreVerbs.contains(verb) {
                let agreement = Self.subjectAgreement[tokens[subject].normalized]
                if let participle = lexicon.participle(of: verb, gender: agreement?.gender ?? .masculine, number: agreement?.number ?? .singular) {
                    issues.append(issue(
                        .participle, .error, from: formIndex, through: formIndex, in: tokens,
                        replacement: matchingCase(of: form.text, participle),
                        explanation: explanations.render(.infinitiveAfterEtre, ["verb": verb, "fix": participle]),
                        source: "Verb form rule · Lexique"
                    ))
                    continue
                }
            }
            issues.append(issue(
                .participle, .warning, from: formIndex, through: formIndex, in: tokens,
                replacement: nil,
                explanation: explanations.render(.bareVerbAfterEtre, ["form": form.normalized]),
                source: "Verb form rule · Lexique"
            ))
        }
        return issues
    }

    // MARK: - Participle agreement with a preceding object

    /// Words that may sit between avoir and its participle without changing the agreement.
    private static let adverbsBeforeParticiple: Set<String> = [
        "pas", "jamais", "plus", "déjà", "bien", "vraiment", "enfin", "toujours", "souvent", "encore", "mal"
    ]

    /// Verbs whose participle stays as it is after que, because que measures or fills time
    /// rather than being their object: "les kilos que j'ai pesé", "les années que j'ai vécu".
    private static let invariantParticipleVerbs: Set<String> = [
        "coûter", "valoir", "peser", "mesurer", "vivre", "durer", "courir", "dormir", "marcher",
        "pouvoir", "devoir", "vouloir", "falloir", "régner"
    ]

    /// The direct object that stands before a form of avoir.
    private struct PrecedingObject {
        /// The object as the explanation names it, such as "les photos".
        let label: String
        /// `nil` when the object doesn't settle a gender, as with the pronoun les.
        let gender: Gender?
        let number: GrammaticalNumber
        /// Whether the gender came from a noun elsewhere in the text rather than the object itself.
        var isInferred = false
    }

    /// Determiners that mark a plural noun, which a later les can stand for.
    private static let pluralDeterminers: Set<String> = [
        "des", "les", "ces", "mes", "tes", "ses", "nos", "vos", "leurs", "quelques", "plusieurs"
    ]

    /// Whether a noun, singular or plural, is one that a conjunction que often follows.
    private func isConjunctionNoun(_ noun: String) -> Bool {
        Self.nounsBeforeConjunctionQue.contains(noun)
            || (noun.hasSuffix("s") && Self.nounsBeforeConjunctionQue.contains(String(noun.dropLast())))
    }

    /// Whether the word at `index` is an adjective the rules can be sure of, so it can sit
    /// between a determiner and its noun, or right after the noun, without hiding the noun.
    private func isSureAdjective(at index: Int, in text: TaggedText) -> Bool {
        let tokens = text.tokens
        guard tokens[index].text.first?.isLowercase == true,
              !lexicon.adjectiveLemmas(of: tokens[index].normalized).isEmpty else { return false }
        return lexicon.noun(tokens[index].normalized) == nil || text.isAdjective(index, certainty: Self.adjectiveLean)
    }

    /// Common adjectives that usually stand before their noun. Many are also nouns in Lexique
    /// ("une belle"), so the tagger is rarely sure of them, but between a determiner and a noun
    /// they can only be adjectives.
    private static let prenominalAdjectiveLemmas: Set<String> = [
        "beau", "bon", "grand", "petit", "joli", "gros", "vieux", "nouveau", "jeune",
        "mauvais", "long", "haut", "meilleur", "autre", "premier", "dernier", "vrai"
    ]

    /// Whether the word at `index` is one of the common adjectives that stand before a noun.
    private func isPrenominalAdjective(at index: Int, in text: TaggedText) -> Bool {
        let token = text.tokens[index]
        guard token.text.first?.isLowercase == true else { return false }
        return lexicon.adjectiveLemmas(of: token.normalized).contains { Self.prenominalAdjectiveLemmas.contains($0) }
    }

    /// The noun and its determiner for the object that ends at `end`, which is either the noun
    /// itself ("les photos"), the noun after an adjective ("les belles photos"), or an adjective
    /// after the noun ("les photos magnifiques"). Returns nil when no determiner opens the phrase.
    private func objectPhrase(endingAt end: Int, in text: TaggedText) -> (determiner: Int, noun: Int)? {
        let tokens = text.tokens
        if isNounAfterDeterminer(at: end, in: text) { return (end - 1, end) }
        // "les belles photos": the adjective sits before the noun.
        if end >= 2, tokens[end - 1].isAdjacentToNext, tokens[end - 2].isAdjacentToNext,
           Self.determiners[tokens[end - 2].normalized] != nil, !text.mayBePronoun[end - 2],
           isSureAdjective(at: end - 1, in: text) || isPrenominalAdjective(at: end - 1, in: text),
           tokens[end].text.first?.isLowercase == true, lexicon.noun(tokens[end].normalized) != nil,
           (text.verbProbability[end] ?? 0) < 0.5 { return (end - 2, end) }
        // "les photos magnifiques": the adjective sits after the noun.
        if end >= 2, isSureAdjective(at: end, in: text), tokens[end - 1].isAdjacentToNext,
           isNounAfterDeterminer(at: end - 1, in: text) { return (end - 2, end - 1) }
        return nil
    }

    /// The gender a later les can take from the plural nouns just before it, or nil when they
    /// don't agree or there are none to read.
    ///
    /// Only the sentence holding les and the one before it are read. The nouns must each follow
    /// a plural determiner and have a gender Lexique is sure of, and all must share one gender,
    /// so "des photos et des livres" leaves les open. Returns the label of the last noun too.
    private func lesAntecedent(before index: Int, in text: TaggedText) -> (gender: Gender, label: String)? {
        let tokens = text.tokens
        let sentences = sentenceRanges(of: tokens)
        guard let current = sentences.firstIndex(where: { $0.contains(index) }) else { return nil }
        let start = sentences[max(current - 1, 0)].lowerBound
        var found: [(gender: Gender, label: String)] = []
        for noun in start..<index where noun >= 1 {
            guard tokens[noun - 1].isAdjacentToNext,
                  Self.pluralDeterminers.contains(tokens[noun - 1].normalized),
                  let entry = lexicon.noun(tokens[noun].normalized), entry.number == .plural,
                  !isConjunctionNoun(tokens[noun].normalized) else { continue }
            // A word that may be a verb, or a noun with no single gender, leaves the pronoun open.
            guard isNounAfterDeterminer(at: noun, in: text, mayEndSentence: true), let gender = entry.gender else { return nil }
            found.append((gender, tokens[noun - 1].normalized + " " + tokens[noun].normalized))
        }
        guard let last = found.last, found.allSatisfy({ $0.gender == last.gender }) else { return nil }
        return last
    }

    /// Finds the direct object before the form of avoir at `auxiliary`, in the two forms
    /// that leave no doubt: the pronoun les ("je les ai pris") and a relative que after a
    /// noun with its determiner ("les photos que j'ai pris"). Returns nil for anything else.
    private func precedingObject(beforeAuxiliaryAt auxiliary: Int, in text: TaggedText) -> PrecedingObject? {
        let tokens = text.tokens

        // "je les ai", "il ne les a": the subject comes first, with ne at most between.
        if tokens[auxiliary - 1].normalized == "les" {
            var subject = auxiliary - 2
            if subject >= 1, ["ne", "n'"].contains(tokens[subject].normalized), tokens[subject].isAdjacentToNext { subject -= 1 }
            guard subject >= 0, tokens[subject].isAdjacentToNext,
                  Self.subjectPronouns.contains(tokens[subject].normalized),
                  !isCoordinated(tokens, subjectAt: subject),
                  subject == 0 || !["que", "qu'"].contains(tokens[subject - 1].normalized) else { return nil }
            if let antecedent = lesAntecedent(before: auxiliary - 1, in: text) {
                return PrecedingObject(label: antecedent.label, gender: antecedent.gender, number: .plural, isInferred: true)
            }
            return PrecedingObject(label: "les", gender: nil, number: .plural)
        }

        // "les photos que j'ai", "la robe qu'elle n'a pas": a noun, que, the subject, avoir.
        var subject = auxiliary - 1
        if subject >= 1, ["ne", "n'"].contains(tokens[subject].normalized), tokens[subject].isAdjacentToNext { subject -= 1 }
        guard subject >= 3, tokens[subject].isAdjacentToNext,
              Self.subjectPronouns.contains(tokens[subject].normalized),
              ["que", "qu'"].contains(tokens[subject - 1].normalized),
              tokens[subject - 2].isAdjacentToNext, tokens[subject - 1].isAdjacentToNext || tokens[subject - 1].normalized == "qu'",
              let phrase = objectPhrase(endingAt: subject - 2, in: text),
              !isConjunctionNoun(tokens[phrase.noun].normalized),
              let noun = lexicon.noun(tokens[phrase.noun].normalized),
              let gender = noun.gender, let number = noun.number else { return nil }
        let words = tokens[phrase.determiner...(subject - 2)]
        let label = words.map(\.normalized).joined(separator: " ").replacingOccurrences(of: "' ", with: "'")
        return PrecedingObject(label: label, gender: gender, number: number)
    }

    /// Flags a past participle that doesn't agree with a direct object placed before avoir:
    /// "je les ai mangé" → "mangés", "les photos que j'ai pris" → "prises".
    ///
    /// Only two objects are judged, since only they are certain: the pronoun les, which fixes
    /// the number but not the gender, and a relative que right after a noun with its
    /// determiner. A participle that already fits is left alone, so is one before an
    /// infinitive ("les photos que j'ai laissé partir"), after a verb that takes no object
    /// here ("les années que j'ai vécu"), or after a noun that que often follows as a
    /// conjunction ("l'idée que j'ai pris la route").
    private func precedingObjectAgreementIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        var issues: [Issue] = []
        for auxiliary in tokens.indices where auxiliary >= 2 && Self.avoirTenses[tokens[auxiliary].normalized] != nil {
            guard tokens[auxiliary].isAdjacentToNext, auxiliary + 1 < tokens.count,
                  let object = precedingObject(beforeAuxiliaryAt: auxiliary, in: text) else { continue }
            var index = auxiliary + 1
            if Self.adverbsBeforeParticiple.contains(tokens[index].normalized), tokens[index].isAdjacentToNext, index + 1 < tokens.count {
                index += 1
            }
            let participle = tokens[index]
            let readings = lexicon.participles(participle.normalized)
            guard participle.text.first?.isLowercase == true,
                  let verb = readings.first?.verb, readings.allSatisfy({ $0.verb == verb }),
                  !Self.etreVerbs.contains(verb), !Self.eitherAuxiliaryVerbs.contains(verb),
                  !Self.invariantParticipleVerbs.contains(verb) else { continue }
            if index + 1 < tokens.count, participle.isAdjacentToNext {
                let next = tokens[index + 1].normalized
                // An infinitive follows: the participle may stay as it is. A determiner follows:
                // que is a conjunction there, and the verb has its own object.
                if lexicon.isInfinitive(next) || Self.determiners[next] != nil { continue }
            }
            let fits = readings.contains { reading in
                (reading.gender == nil || object.gender == nil || reading.gender == object.gender)
                    && (reading.number == nil || reading.number == object.number)
            }
            guard !fits,
                  let fix = lexicon.participle(of: verb, gender: object.gender ?? .masculine, number: object.number),
                  fix != participle.normalized else { continue }
            // A gender read from another sentence could be wrong, so when the number is already
            // right, only the gender is in question and it stays a warning.
            let numberFits = readings.contains { $0.number == nil || $0.number == object.number }
            let severity: Severity = object.isInferred && numberFits ? .warning : .error

            let explanation: Explanation
            if object.gender == nil {
                let feminine = lexicon.participle(of: verb, gender: .feminine, number: .plural) ?? fix
                explanation = explanations.render(.participleAgreesWithLes, ["fix": fix, "feminine": feminine])
            } else {
                explanation = explanations.render(.participleAgreesWithObject, ["object": object.label, "fix": fix])
            }
            issues.append(issue(
                .participle, severity, from: index, through: index, in: tokens,
                replacement: matchingCase(of: participle.text, fix),
                explanation: explanation,
                source: "Participle agreement rule · Lexique"
            ))
        }
        return issues
    }

    // MARK: - Tense in an account of the past

    /// Words that put the sentence they are in firmly in the past.
    private static let pastAnchors: Set<String> = ["hier", "avant-hier", "autrefois", "jadis"]

    /// Time nouns that "dernier" or "dernière" follows to say the past: "la semaine dernière".
    private static let lastTimeNouns: Set<String> = [
        "semaine", "mois", "année", "an", "week-end", "weekend", "soir", "nuit", "été", "hiver", "printemps", "automne",
        "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"
    ]

    /// Words that say something is true now or often, which make a present verb right.
    private static let presentMarkers: Set<String> = [
        "aujourd'hui", "maintenant", "encore", "toujours", "demain", "actuellement", "ici", "souvent",
        "d'habitude", "généralement", "chaque", "habituellement", "désormais", "bientôt", "ce", "cette", "cet"
    ]

    /// The weather and conditions a present "il fait ..." names.
    private static let weatherWords: Set<String> = [
        "beau", "froid", "chaud", "mauvais", "gris", "sombre", "lourd", "humide", "doux", "frais", "nuit", "jour"
    ]

    /// What "il y a du ..." can name when it describes the weather.
    private static let weatherNouns: Set<String> = ["vent", "soleil", "brouillard", "nuages", "brume", "orage"]

    /// Forms of être in the present, for a compound past such as "je suis allé".
    private static let presentEtreForms: Set<String> = ["suis", "es", "est", "sommes", "êtes", "sont"]

    /// The token ranges of each sentence, which end at . ! ? … or a line break.
    private func sentenceRanges(of tokens: [Token]) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var start = 0
        for index in tokens.indices where tokens[index].gap.contains(where: { $0.isNewline || ".!?…".contains($0) }) {
            ranges.append(start..<(index + 1))
            start = index + 1
        }
        if start < tokens.count { ranges.append(start..<tokens.count) }
        return ranges
    }

    /// The word that puts a sentence in the past, such as "hier" or "dernière" after "semaine".
    private func pastAnchor(in range: Range<Int>, of tokens: [Token]) -> String? {
        for index in range {
            let word = tokens[index].normalized
            if Self.pastAnchors.contains(word) { return word }
            if ["dernier", "dernière"].contains(word), index > range.lowerBound,
               Self.lastTimeNouns.contains(tokens[index - 1].normalized) {
                return "\(tokens[index - 1].normalized) \(word)"
            }
        }
        return nil
    }

    /// Whether the sentence has a verb already in the past: a compound with avoir or être,
    /// or an imparfait form.
    private func hasPastVerb(in range: Range<Int>, of tokens: [Token]) -> Bool {
        for index in range {
            let word = tokens[index].normalized
            let readings = lexicon.conjugations(word)
            if !readings.isEmpty, readings.allSatisfy({ $0.codes.allSatisfy { $0.hasPrefix("ii") } }) { return true }
            let isAuxiliary = ["ai", "as", "a", "avons", "avez", "ont"].contains(word) || Self.presentEtreForms.contains(word)
            guard isAuxiliary else { continue }
            for next in (index + 1)..<min(index + 4, range.upperBound) where !lexicon.participles(tokens[next].normalized).isEmpty {
                return true
            }
        }
        return false
    }

    /// The weather and scene clauses in the present within a sentence, as the verb's index
    /// and the imparfait form that would replace it.
    private func presentSceneVerbs(in range: Range<Int>, of tokens: [Token]) -> [(index: Int, present: String, fix: String)] {
        var found: [(index: Int, present: String, fix: String)] = []
        for index in range where tokens[index].normalized == "il" && index + 1 < range.upperBound {
            let verb = tokens[index + 1]
            let followedBy = index + 2 < range.upperBound ? tokens[index + 2].normalized : ""
            var imparfait: String?
            if verb.normalized == "fait", Self.weatherWords.contains(followedBy) {
                imparfait = lexicon.conjugate("faire", "ii3s")
            } else if verb.normalized == "pleut" {
                imparfait = lexicon.conjugate("pleuvoir", "ii3s")
            } else if verb.normalized == "neige" {
                imparfait = lexicon.conjugate("neiger", "ii3s")
            } else if verb.normalized == "y", index + 3 < range.upperBound, tokens[index + 2].normalized == "a",
                      ["du", "de", "des"].contains(tokens[index + 3].normalized),
                      tokens[(index + 4)..<min(index + 6, range.upperBound)].contains(where: { Self.weatherNouns.contains($0.normalized) }) {
                imparfait = lexicon.conjugate("avoir", "ii3s")
                found.append((index + 2, "a", imparfait ?? "avait"))
                continue
            }
            if let imparfait { found.append((index + 1, verb.normalized, imparfait)) }
        }
        return found
    }

    /// Suggests the imparfait for the weather or a scene described in the present right after
    /// an account that is clearly in the past: "Hier, j'ai pris des photos. Il fait froid."
    ///
    /// It is only a suggestion, since the present is right when the writer means it's still
    /// true today. It needs a past anchor such as hier or "la semaine dernière" and a verb
    /// already in the past in the same sentence, and it reads at most the next two sentences,
    /// stopping at one that says something is true now ("aujourd'hui", "maintenant", "encore").
    private func narrativeTenseIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        let sentences = sentenceRanges(of: tokens)
        var issues: [Issue] = []
        var reported: Set<Int> = []
        for (position, range) in sentences.enumerated() {
            guard let anchor = pastAnchor(in: range, of: tokens), hasPastVerb(in: range, of: tokens) else { continue }
            // A scene in the same sentence as the anchor, unless a word says it's true now or it's quoted.
            let ownWords = tokens[range].map(\.normalized)
            let ownQuote = tokens[range].contains { "«»\"“”".contains($0.text.first ?? " ") || $0.gap.contains("«") }
            if !ownQuote, !ownWords.contains(where: { Self.presentMarkers.contains($0) }) {
                for scene in presentSceneVerbs(in: range, of: tokens) where !reported.contains(scene.index) {
                    reported.insert(scene.index)
                    issues.append(tenseIssue(scene, anchor: anchor, in: tokens))
                }
            }
            for next in (position + 1)..<min(position + 3, sentences.count) {
                // A blank line ends the account: the next paragraph starts fresh.
                if tokens[range.upperBound - 1].gap.filter(\.isNewline).count >= 2 { break }
                let following = sentences[next]
                let words = tokens[following].map(\.normalized)
                let hasQuote = tokens[following].contains { "«»\"“”".contains($0.text.first ?? " ") || $0.gap.contains("«") }
                guard !hasQuote, !words.contains(where: { Self.presentMarkers.contains($0) }),
                      pastAnchor(in: following, of: tokens) == nil else { break }
                for scene in presentSceneVerbs(in: following, of: tokens) where !reported.contains(scene.index) {
                    reported.insert(scene.index)
                    issues.append(tenseIssue(scene, anchor: anchor, in: tokens))
                }
            }
        }
        return issues
    }

    /// The imparfait suggestion for one present scene verb.
    private func tenseIssue(
        _ scene: (index: Int, present: String, fix: String),
        anchor: String,
        in tokens: [Token]
    ) -> Issue {
        issue(
            .tense, .suggestion, from: scene.index, through: scene.index, in: tokens,
            replacement: matchingCase(of: tokens[scene.index].text, scene.fix),
            explanation: explanations.render(.tenseInNarrative, [
                "anchor": anchor, "present": scene.present, "fix": scene.fix
            ]),
            source: "Narrative tense rule"
        )
    }

    /// The reflexive pronouns each subject takes: je me, tu te, il se, nous nous.
    private static let reflexivePronouns: [String: Set<String>] = [
        "je": ["me", "m'"], "tu": ["te", "t'"],
        "il": ["se", "s'"], "elle": ["se", "s'"], "on": ["se", "s'"], "ils": ["se", "s'"], "elles": ["se", "s'"],
        "nous": ["nous"], "vous": ["vous"]
    ]

    /// Each reflexive pronoun written whole and elided.
    private static let reflexiveForms: [String: (whole: String, elided: String)] = [
        "me": ("me", "m'"), "m'": ("me", "m'"), "te": ("te", "t'"), "t'": ("te", "t'"),
        "se": ("se", "s'"), "s'": ("se", "s'"), "nous": ("nous", "nous"), "vous": ("vous", "vous")
    ]

    /// Returns the subject of the reflexive pronoun at `index`, when the pronoun matches it,
    /// with at most ne between: "il s'", "je ne me", "nous nous". Returns nil otherwise.
    private func reflexiveSubject(at index: Int, in tokens: [Token]) -> Int? {
        var subject = index - 1
        if subject >= 0, ["ne", "n'"].contains(tokens[subject].normalized), tokens[subject].isAdjacentToNext { subject -= 1 }
        guard subject >= 0, tokens[subject].isAdjacentToNext,
              Self.reflexivePronouns[tokens[subject].normalized]?.contains(tokens[index].normalized) == true,
              !isCoordinated(tokens, subjectAt: subject) else { return nil }
        return subject
    }

    /// Whether the word at `index` is a reflexive pronoun followed by a form of avoir, as in
    /// "je me ai levé", which the reflexive auxiliary rule fixes.
    private func isReflexiveBeforeAvoir(at index: Int, in tokens: [Token]) -> Bool {
        index + 1 < tokens.count && tokens[index].isAdjacentToNext
            && Self.avoirTenses[tokens[index + 1].normalized] != nil
            && reflexiveSubject(at: index, in: tokens) != nil
    }

    /// Flags avoir after a reflexive pronoun, since a reflexive verb always takes être in
    /// the compound past: "il s'a trompé" → "il s'est trompé", "nous nous avons couchés"
    /// → "nous nous sommes couchés".
    ///
    /// The pronoun must match its subject, so "il m'a vu" and "vous nous avez vus", where it
    /// is an object, are left alone, and a past participle must follow, after at most one
    /// negation word. The learner's participle is kept.
    private func reflexiveAuxiliaryIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) {
            let reflexive = tokens[index]
            let auxiliary = tokens[index + 1]
            guard let forms = Self.reflexiveForms[reflexive.normalized],
                  isReflexiveBeforeAvoir(at: index, in: tokens), auxiliary.isAdjacentToNext,
                  let subjectIndex = reflexiveSubject(at: index, in: tokens),
                  let tense = Self.avoirTenses[auxiliary.normalized],
                  let person = Self.subjectPersons[tokens[subjectIndex].normalized],
                  let etre = lexicon.conjugate("être", tense + person) else { continue }
            var participleIndex = index + 2
            if ["pas", "jamais", "plus", "rien"].contains(tokens[participleIndex].normalized),
               tokens[participleIndex].isAdjacentToNext, participleIndex + 1 < tokens.count {
                participleIndex += 1
            }
            guard !lexicon.participles(tokens[participleIndex].normalized).isEmpty else { continue }

            // "s'a" becomes "s'est", but "s'ont" becomes "se sont".
            let elides = etre.first.map { "aeiouéèê".contains($0) } == true && forms.elided.hasSuffix("'")
            let pronoun = elides ? forms.elided : forms.whole + " "
            let replacement = matchingCase(of: reflexive.text, pronoun) + etre
            let subject = tokens[subjectIndex].normalized
            issues.append(issue(
                .auxiliary, .error, from: index, through: index + 1, in: tokens,
                replacement: replacement,
                explanation: explanations.render(.reflexiveAuxiliary, ["fix": subject + " " + pronoun + etre]),
                source: "Auxiliary rule · reflexive verb"
            ))
        }
        return issues
    }

    // MARK: - Conjugation

    /// Tenses in the order a fix prefers them when a form could belong to several.
    private static let tensePriority = ["ip", "ii", "if", "cp", "sp", "is", "si"]

    /// Words after which nous, vous or elle is an object or follows a preposition rather than
    /// being the subject: "il nous parle", "pour vous aider", "lui et elle sont partis".
    private static let notBeforeSubject: Set<String> = [
        "je", "j'", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles", "ne", "n'",
        "et", "ou", "à", "de", "d'", "pour", "avec", "chez", "sans", "sur", "sous", "par",
        "vers", "contre", "entre", "après", "avant", "devant", "derrière", "comme", "que", "qu'"
    ]

    /// Flags a verb that doesn't take its subject pronoun's person: "je va" → "vais",
    /// "ils mange" → "mangent".
    ///
    /// A form is flagged only when no reading of it, for any verb or tense, fits the subject,
    /// so "je suis" (être or suivre) and "je mange" (present or subjunctive) are never in doubt.
    /// The fix keeps the verb and tense and changes the person.
    private func conjugationIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast() {
            let subject = tokens[index]
            let verbToken = tokens[index + 1]
            // Je, tu, il, ils and on are always subjects, so "parce que j'était" is judged too;
            // after que, et or a preposition, nous, vous, elle and elles may be objects.
            let alwaysSubject = ["je", "j'", "tu", "il", "ils", "on"].contains(subject.normalized)
            guard let person = Self.subjectPersons[subject.normalized], subject.isAdjacentToNext,
                  alwaysSubject || index == 0 || !tokens[index - 1].isAdjacentToNext
                    || !Self.notBeforeSubject.contains(tokens[index - 1].normalized) else { continue }
            // Lexique lists n' and y as verb forms; a pronoun, ne or an elision is never the verb here.
            guard !Self.preverbalWords.contains(verbToken.normalized), !verbToken.normalized.hasSuffix("'") else { continue }
            let readings = lexicon.conjugations(verbToken.normalized)
            // "je vous suis": after another subject pronoun, nous or vous is the object.
            if ["nous", "vous"].contains(subject.normalized), index > 0,
               Self.subjectPronouns.contains(tokens[index - 1].normalized) { continue }
            // "le boulanger nous a donné": mid-clause, nous or vous before a third-person verb is the object.
            if ["nous", "vous"].contains(subject.normalized), index > 0, !tokens[index - 1].endsClause,
               readings.contains(where: { $0.codes.contains { $0.hasSuffix("3s") || $0.hasSuffix("3p") } }) { continue }
            // "suis" is both être and suivre: when one reading is être or avoir, that's the
            // one a learner means ("nous suis allés" → "nous sommes allés").
            let auxiliaries = readings.filter { ["être", "avoir"].contains($0.verb) }
            let chosen = readings.count == 1 ? readings.first : (auxiliaries.count == 1 ? auxiliaries.first : nil)
            guard !readings.isEmpty,
                  !readings.contains(where: { $0.codes.contains { $0.hasSuffix(person) } }),
                  let reading = chosen,
                  let tense = Self.tensePriority.first(where: { tense in reading.codes.contains { $0.hasPrefix(tense) } }),
                  let fix = lexicon.conjugate(reading.verb, tense + person),
                  fix != verbToken.normalized else { continue }

            // "j'va" can't keep its elision: it becomes "je vais".
            let keepsElision = subject.normalized != "j'" || fix.first.map { "aeiouyàâéèêëîïôûh".contains($0) } == true
            let first = keepsElision ? index + 1 : index
            let replacement = keepsElision
                ? matchingCase(of: verbToken.text, fix)
                : matchingCase(of: subject.text, "je") + " " + fix
            issues.append(issue(
                .conjugation, .error, from: first, through: index + 1, in: tokens,
                replacement: replacement,
                explanation: explanations.render(.subjectVerb, [
                    "subject": subject.normalized == "j'" ? "je" : subject.normalized,
                    "verb": reading.verb,
                    "fix": fix
                ]),
                source: "Conjugation rule · Lexique"
            ))
        }
        return issues
    }

    /// Words that can sit between aller and its infinitive: "il va peut-être pleuvoir".
    private static let wordsBeforeNearFutureVerb: Set<String> = [
        "peut-être", "bien", "encore", "déjà", "toujours", "vraiment", "aussi", "pas", "plus", "jamais"
    ]

    /// Words Lexique lists as verb forms that aren't verbs after aller: "il va entre les
    /// arbres", "je vais puis je reviens", "il va soit à Paris, soit à Lyon".
    private static let notNearFutureVerbs: Set<String> = ["entre", "puis", "soit"]

    /// Flags a conjugated verb where aller needs an infinitive: "il va pleut" → "pleuvoir".
    ///
    /// The word must be a verb form and nothing else, with one verb behind it, so "elle va
    /// mieux" and "je vais lui parler" are never in doubt. Punctuation ends the search,
    /// which keeps "je vais bien, mange ta soupe" silent.
    private func nearFutureIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices {
            guard let person = Self.subjectPersons[tokens[index].normalized], tokens[index].isAdjacentToNext else { continue }
            var position = index + 1
            if position < tokens.count, ["ne", "n'"].contains(tokens[position].normalized), tokens[position].isAdjacentToNext {
                position += 1
            }
            guard position < tokens.count, tokens[position].isAdjacentToNext,
                  lexicon.conjugations(tokens[position].normalized).contains(where: { $0.verb == "aller" && $0.codes.contains("ip" + person) }) else { continue }
            position += 1
            while position < tokens.count, Self.wordsBeforeNearFutureVerb.contains(tokens[position].normalized),
                  tokens[position].isAdjacentToNext {
                position += 1
            }
            guard position < tokens.count else { continue }

            // "je vais peux être aller": peut-être (maybe) written as two words. The fix is
            // the adverb, never the infinitive, which would give "je vais pouvoir être aller".
            // It's offered only when an infinitive follows, which the near future needs: in
            // "je vais peut être fatigué" the fix alone would still be wrong, so the rule stays
            // silent there rather than suggest broken French.
            if ["peux", "peut"].contains(tokens[position].normalized), tokens[position].isAdjacentToNext,
               position + 1 < tokens.count, tokens[position + 1].normalized == "être" {
                guard tokens[position + 1].isAdjacentToNext, position + 2 < tokens.count,
                      lexicon.isInfinitive(tokens[position + 2].normalized) else { continue }
                let fix = matchingCase(of: tokens[position].text, "peut-être")
                issues.append(issue(
                    .lookAlike, .error, from: position, through: position + 1, in: tokens,
                    replacement: fix,
                    explanation: explanations.render(.wordChoice, [
                        "note": "Peut-être (maybe) is one word, with a hyphen.", "fix": "peut-être"
                    ]),
                    source: "Conjugation rule · Lexique"
                ))
                continue
            }

            let verbToken = tokens[position]
            let word = verbToken.normalized
            // A capital marks a name, and Lexique lists some as verb forms: Marie, Calais, Vienne.
            guard verbToken.text.first?.isLowercase == true,
                  !Self.preverbalWords.contains(word), !Self.notNearFutureVerbs.contains(word),
                  !lexicon.isInfinitive(word), lexicon.noun(word) == nil, lexicon.adjectiveLemmas(of: word).isEmpty else { continue }
            let readings = lexicon.conjugations(word)
            guard readings.count == 1, let reading = readings.first else { continue }

            issues.append(issue(
                .conjugation, .error, from: position, through: position, in: tokens,
                replacement: matchingCase(of: verbToken.text, reading.verb),
                explanation: explanations.render(.nearFutureInfinitive, ["fix": reading.verb]),
                source: "Conjugation rule · Lexique"
            ))
        }
        return issues
    }

    // MARK: - Si clauses

    /// Flags the future or the conditional after si meaning "if": "si tu viendras" → "viens",
    /// "si j'aurais" → "avais". The future becomes the present and the conditional the imperfect.
    ///
    /// Only a si (or s'il) that opens a sentence or follows a comma is judged: after a verb,
    /// "je ne sais pas si tu viendras" means "whether", and the future is correct there.
    private func siClauseIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) {
            let si = tokens[index]
            let subject = tokens[index + 1]
            // "s'il" is si elided before il; elsewhere s' is se, as in "il s'est levé".
            let isSi = si.normalized == "si" || (si.normalized == "s'" && ["il", "ils"].contains(subject.normalized))
            guard isSi, si.isAdjacentToNext, subject.isAdjacentToNext,
                  index == 0 || tokens[index - 1].endsClause else { continue }
            // A pronoun, or a short noun subject: "si la mairie nous aurait consultés".
            let person: String
            var verbIndex: Int
            if let pronoun = Self.subjectPersons[subject.normalized] {
                person = pronoun; verbIndex = index + 2
            } else if si.normalized == "si", let noun = nounSubject(at: index + 1, in: tokens) {
                person = noun.person; verbIndex = noun.end
            } else {
                continue
            }

            // Look past ne and object pronouns: "si tu ne viendras pas", "si tu m'aideras".
            let firstVerb = verbIndex
            guard verbIndex < tokens.count else { continue }
            while verbIndex < tokens.count - 1, verbIndex < firstVerb + 2,
                  Self.preverbalWords.contains(tokens[verbIndex].normalized), tokens[verbIndex].isAdjacentToNext {
                verbIndex += 1
            }
            let verbToken = tokens[verbIndex]
            let readings = lexicon.conjugations(verbToken.normalized)
            guard let reading = readings.first, readings.count == 1,
                  reading.codes.allSatisfy({ $0.hasPrefix("if") || $0.hasPrefix("cp") }),
                  reading.codes.contains(where: { $0.hasSuffix(person) }) else { continue }

            let isFuture = reading.codes.contains { $0.hasPrefix("if") }
            guard let fix = lexicon.conjugate(reading.verb, (isFuture ? "ip" : "ii") + person) else { continue }
            issues.append(issue(
                .siClause, .error, from: verbIndex, through: verbIndex, in: tokens,
                replacement: matchingCase(of: verbToken.text, fix),
                explanation: explanations.render(.siClause, ["tense": isFuture ? "present" : "imperfect", "fix": fix]),
                source: "Si clause rule · Lexique"
            ))
        }
        return issues
    }

    /// Verbs after which si or quand opens a question, not a condition or a time: "je ne sais
    /// pas si tu viendras", "je te dirai quand il arrive", "on verra si ça marche".
    private static let questionVerbs: Set<String> = [
        "savoir", "demander", "voir", "dire", "ignorer", "vérifier", "regarder", "comprendre",
        "décider", "deviner", "expliquer", "examiner", "juger", "chercher", "douter", "préciser",
        "indiquer", "annoncer", "révéler", "apprendre", "découvrir", "interroger", "hésiter"
    ]

    /// Verbs whose conditional softens a request or a suggestion, which is correct after
    /// si + present: "si tu veux, on pourrait aller au cinéma", "si tu as mal, tu devrais dormir".
    private static let politeConditionalVerbs: Set<String> = [
        "pouvoir", "vouloir", "devoir", "aimer", "falloir", "préférer", "valoir"
    ]

    /// Returns the subject pronoun at `index` and its verb, looking past ne and object
    /// pronouns, as in "je t'appellerai" or "il ne le fera pas"; nil when no pronoun opens there.
    private func subjectAndVerb(at index: Int, in tokens: [Token]) -> (subject: Int, verb: Int, person: String)? {
        guard index < tokens.count - 1, tokens[index].isAdjacentToNext,
              let person = Self.subjectPersons[tokens[index].normalized] else { return nil }
        var verb = index + 1
        while verb < tokens.count - 1, verb < index + 4,
              Self.preverbalWords.contains(tokens[verb].normalized), tokens[verb].isAdjacentToNext {
            verb += 1
        }
        guard !Self.preverbalWords.contains(tokens[verb].normalized), !tokens[verb].normalized.hasSuffix("'") else { return nil }
        return (index, verb, person)
    }

    /// Returns the verb's one reading, or nil when Lexique gives it more than one verb.
    private func onlyReading(of token: Token) -> Lexicon.Conjugation? {
        let readings = lexicon.conjugations(token.normalized)
        guard readings.count == 1 else { return nil }
        return readings.first
    }

    /// Whether every code of `reading` is in `tense`, one of them for `person`: "achèterai" is
    /// only ever the future, so it is surely "if" for "1s".
    private func isOnly(_ reading: Lexicon.Conjugation, _ tense: String, for person: String) -> Bool {
        reading.codes.allSatisfy { $0.hasPrefix(tense) } && reading.codes.contains(tense + person)
    }

    /// Returns the index of the first word of the clause that holds `index`: the word after
    /// the last punctuation mark or line break before it, or the first word of the text.
    private func clauseStart(before index: Int, in tokens: [Token]) -> Int {
        var start = index
        while start > 0, !tokens[start - 1].endsClause { start -= 1 }
        return start
    }

    /// Returns the index of the word after the first comma at or after `index`, or nil when
    /// the sentence ends first.
    private func clauseAfterComma(from index: Int, in tokens: [Token]) -> Int? {
        var position = index
        while position < tokens.count - 1 {
            if tokens[position].endsClause {
                return TaggedText.mark(in: tokens[position].gap) == "," ? position + 1 : nil
            }
            position += 1
        }
        return nil
    }

    /// Returns the other clause's subject and verb for a si or quand clause whose first word
    /// is at `start` and whose verb is at `verb`: after the comma when the clause opens the
    /// sentence, or at the start of the clause before it otherwise. A main verb that asks a
    /// question, as in "je ne sais pas si", returns nil.
    private func otherClause(
        ofClauseAt start: Int, verb: Int, in tokens: [Token]
    ) -> (subject: Int, verb: Int, person: String)? {
        if start == 0 || tokens[start - 1].endsClause {
            guard let next = clauseAfterComma(from: verb, in: tokens) else { return nil }
            return subjectAndVerb(at: next, in: tokens)
        }
        guard tokens[start - 1].isAdjacentToNext,
              let main = subjectAndVerb(at: clauseStart(before: start, in: tokens), in: tokens),
              main.verb < start,
              let reading = onlyReading(of: tokens[main.verb]),
              !Self.questionVerbs.contains(reading.verb) else { return nil }
        return main
    }

    /// Flags the other half of a si sentence when its tense doesn't match the si clause:
    /// "si j'avais plus d'argent, j'achèterai" → "achèterais", "si j'ai le temps, je
    /// marcherais" → "marcherai", in either order.
    ///
    /// Si + imperfect takes the conditional, so only a future after it is flagged. Si + present
    /// takes the present, future or imperative, so only a conditional is flagged, unless it is
    /// a polite one ("on pourrait"). Both verbs must have a single, certain reading, the other
    /// clause must open with a subject pronoun, and même si, comme si and si after a verb such
    /// as savoir are left alone.
    private func siResultIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) {
            let si = tokens[index]
            let subject = tokens[index + 1]
            let isSi = si.normalized == "si" || (si.normalized == "s'" && ["il", "ils"].contains(subject.normalized))
            guard isSi, si.isAdjacentToNext,
                  index == 0 || tokens[index - 1].endsClause
                    || !["même", "comme"].contains(tokens[index - 1].normalized),
                  let siClause = subjectAndVerb(at: index + 1, in: tokens),
                  let siReading = onlyReading(of: tokens[siClause.verb]) else { continue }
            let isImperfect = isOnly(siReading, "ii", for: siClause.person)
            let isPresent = siReading.codes.contains("ip" + siClause.person)
                && !siReading.codes.contains { $0.hasPrefix("ii") || $0.hasPrefix("if") || $0.hasPrefix("cp") }
            guard isImperfect || isPresent,
                  let other = otherClause(ofClauseAt: index, verb: siClause.verb, in: tokens),
                  other.verb != siClause.verb else { continue }

            let verbToken = tokens[other.verb]
            guard let reading = onlyReading(of: verbToken) else { continue }
            let wrongTense = isImperfect ? "if" : "cp"
            let rightTense = isImperfect ? "cp" : "if"
            guard isOnly(reading, wrongTense, for: other.person),
                  isImperfect || !Self.politeConditionalVerbs.contains(reading.verb),
                  let fix = lexicon.conjugate(reading.verb, rightTense + other.person),
                  fix != verbToken.normalized else { continue }
            issues.append(issue(
                .siClause, .error, from: other.verb, through: other.verb, in: tokens,
                replacement: matchingCase(of: verbToken.text, fix),
                explanation: explanations.render(.siClauseResult, [
                    "tense": isImperfect ? "imperfect" : "present",
                    "other": isImperfect ? "conditional" : "future",
                    "fix": fix
                ]),
                source: "Si clause rule · Lexique"
            ))
        }
        return issues
    }

    // MARK: - Future after quand

    /// Returns the time word that opens a clause at `index`, with the index of its first word:
    /// quand, lorsque, dès que or aussitôt que. Returns nil for any other word.
    private func quandTrigger(at index: Int, in tokens: [Token]) -> (name: String, start: Int)? {
        let word = tokens[index].normalized
        if word == "quand" { return ("quand", index) }
        if word == "lorsque" || word == "lorsqu'" { return ("lorsque", index) }
        guard ["que", "qu'"].contains(word), index > 0, tokens[index - 1].isAdjacentToNext else { return nil }
        let previous = tokens[index - 1].normalized
        return ["dès", "aussitôt"].contains(previous) ? (previous + " que", index - 1) : nil
    }

    /// Flags the present after quand, lorsque, dès que or aussitôt que when the other clause is
    /// in the future: "quand j'arrive demain, je t'appellerai" → "arriverai".
    ///
    /// French puts both actions in the future where English uses the present. A present in
    /// the other clause is a habit ("quand il pleut, je cours"), so it stays silent, as does
    /// quand after a verb such as savoir or dire, where it asks a question.
    private func futureAfterQuandIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) {
            guard tokens[index].isAdjacentToNext,
                  let trigger = quandTrigger(at: index, in: tokens),
                  let clause = subjectAndVerb(at: index + 1, in: tokens) else { continue }
            let verbToken = tokens[clause.verb]
            guard let reading = onlyReading(of: verbToken),
                  reading.codes.contains("ip" + clause.person),
                  !reading.codes.contains(where: { $0.hasPrefix("ii") || $0.hasPrefix("if") || $0.hasPrefix("cp") }),
                  let other = otherClause(ofClauseAt: trigger.start, verb: clause.verb, in: tokens),
                  other.verb != clause.verb,
                  let otherReading = onlyReading(of: tokens[other.verb]),
                  isOnly(otherReading, "if", for: other.person),
                  let fix = lexicon.conjugate(reading.verb, "if" + clause.person),
                  fix != verbToken.normalized,
                  // "quand j'arrive" keeps its elision only before a vowel.
                  tokens[clause.subject].normalized != "j'" || fix.first.map({ "aeiouyàâéèêëîïôûh".contains($0) }) == true
            else { continue }
            issues.append(issue(
                .futureAfterQuand, .error, from: clause.verb, through: clause.verb, in: tokens,
                replacement: matchingCase(of: verbToken.text, fix),
                explanation: explanations.render(.futureAfterQuand, ["trigger": trigger.name, "fix": fix]),
                source: "Future after quand rule · Lexique"
            ))
        }
        return issues
    }

    /// Whether the pronoun at `index` is only part of the subject, as elle in "lui et elle sont partis".
    private func isCoordinated(_ tokens: [Token], subjectAt index: Int) -> Bool {
        index > 0 && tokens[index - 1].isAdjacentToNext && ["et", "ou", "ni"].contains(tokens[index - 1].normalized)
    }

    // MARK: - Subjunctive

    /// Fixed phrases that put the verb after their que in the subjunctive, as the words
    /// before que, with the name the explanation gives each one.
    ///
    /// Bien que is left out here: "je sais bien que tu viens" is correct, so it only counts
    /// at the start of a clause, which `subjunctiveTrigger(before:in:)` checks.
    private static let subjunctivePhrases: [(words: [String], name: String)] = [
        (["il", "faut"], "il faut que"),
        (["pour"], "pour que"),
        (["avant"], "avant que"),
        (["sans"], "sans que"),
        (["à", "moins"], "à moins que"),
        (["jusqu'", "à", "ce"], "jusqu'à ce que"),
        (["il", "est", "important"], "il est important que"),
        (["il", "est", "nécessaire"], "il est nécessaire que"),
        (["c'", "est", "dommage"], "c'est dommage que")
    ]

    /// Adjectives of feeling that take the subjunctive after être and que, by the name the
    /// explanation gives each.
    private static let subjunctiveFeelings: [String: String] = [
        "content": "être content que", "contente": "être content que",
        "contents": "être content que", "contentes": "être content que",
        "triste": "être triste que", "tristes": "être triste que"
    ]

    /// Returns the `count` words just before `index`, when nothing but spaces separates
    /// them from each other and from the word at `index`; returns nil otherwise.
    private func adjacentWords(_ count: Int, before index: Int, in tokens: [Token]) -> [String]? {
        guard index - count >= 0 else { return nil }
        let range = (index - count)..<index
        guard range.allSatisfy({ tokens[$0].isAdjacentToNext }) else { return nil }
        return range.map { tokens[$0].normalized }
    }

    /// Returns the name of the subjunctive trigger that ends right before the que or qu' at
    /// `index`, such as "il faut que" or "vouloir que", or nil when there is none.
    ///
    /// The list is closed and every phrase must sit directly before que, so penser que,
    /// espérer que, après que and a relative que ("le livre que je lis") never match. A
    /// vouloir or aimer after ne is the restrictive ne… que ("je ne veux que du pain"), so
    /// it doesn't count.
    private func subjunctiveTrigger(before index: Int, in tokens: [Token]) -> String? {
        for phrase in Self.subjunctivePhrases where adjacentWords(phrase.words.count, before: index, in: tokens) == phrase.words {
            return phrase.name
        }
        guard let previous = adjacentWords(1, before: index, in: tokens)?.first else { return nil }

        // Bien que only at the start of a clause: "Bien qu'il ait froid, il court."
        if previous == "bien", index == 1 || tokens[index - 2].endsClause {
            return "bien que"
        }
        let isAfterNe = (1...2).contains { distance in
            adjacentWords(distance, before: index - 1, in: tokens).map { ["ne", "n'"].contains($0[0]) } == true
        }
        if isForm(previous, of: "vouloir"), !isAfterNe {
            return "vouloir que"
        }
        if ["aimerais", "aimerait"].contains(previous), !isAfterNe {
            return "aimer que"
        }
        if isForm(previous, of: "regretter"), !lexicon.participles(previous).contains(where: { $0.verb == "regretter" }), !isAfterNe {
            return "regretter que"
        }
        guard let before = adjacentWords(2, before: index, in: tokens)?.first else { return nil }
        // "j'aurais aimé que", "elle aurait préféré que": a wish about the past.
        if ["aimé", "préféré", "voulu", "souhaité"].contains(previous),
           ["aurais", "aurait", "aurions", "auriez", "auraient"].contains(before) {
            return previous == "aimé" ? "aimer que" : previous == "préféré" ? "préférer que" : previous == "voulu" ? "vouloir que" : "souhaiter que"
        }
        if previous == "peur", isForm(before, of: "avoir") {
            return "avoir peur que"
        }
        if let feeling = Self.subjunctiveFeelings[previous], isForm(before, of: "être") {
            return feeling
        }
        if previous == "doute", before == "je" {
            return "douter que"
        }
        return nil
    }

    /// Returns the present subjunctive of `verb` for `person`, such as "fasse" for faire and "1s".
    ///
    /// With nous and vous, the present subjunctive of nearly every verb is spelled like the
    /// imperfect (nous allions, vous parliez), and Lexique tags most of those forms as
    /// imperfect only. The imperfect stands in when no subjunctive is listed, except for the
    /// verbs whose forms differ. Lexique tags fassions and soyez, but not refassions, so
    /// their whole families are left out.
    private func presentSubjunctive(of verb: String, _ person: String) -> String? {
        if let form = lexicon.conjugate(verb, "sp" + person) { return form }
        guard ["1p", "2p"].contains(person),
              !Self.irregularSubjunctiveEndings.contains(where: { verb.hasSuffix($0) }) else { return nil }
        return lexicon.conjugate(verb, "ii" + person)
    }

    /// Infinitive endings of the verbs whose nous and vous subjunctive isn't the imperfect:
    /// faire and its compounds (satisfaire), pouvoir, savoir, être and avoir.
    private static let irregularSubjunctiveEndings = ["faire", "pouvoir", "savoir", "être", "avoir"]

    /// Flags an indicative verb where a trigger needs the present subjunctive: "il faut que je
    /// fais" → "fasse", "je veux que tu viens" → "viennes".
    ///
    /// The subject must be a pronoun right after que, with only ne or object pronouns before
    /// the verb. A form with any subjunctive reading is left alone, so "il faut que je parle"
    /// (the same in both moods), a literary "qu'il vînt" and a subjunctive in the wrong person,
    /// which the conjugation rule fixes, are never flagged. When the verb could belong to two
    /// verbs whose subjunctives differ, as suis (être or suivre), the rule stays silent.
    private func subjunctiveIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) {
            let que = tokens[index]
            guard ["que", "qu'"].contains(que.normalized),
                  let subjectIndex = subjectAfterQue(at: index, in: tokens),
                  let trigger = subjunctiveTrigger(before: index, in: tokens) else { continue }
            let subject = tokens[subjectIndex]
            // A pronoun, or a short noun subject: "bien que la mise en œuvre est coûteuse".
            let person: String
            var verbIndex: Int
            if subject.isAdjacentToNext, let pronoun = Self.subjectPersons[subject.normalized] {
                person = pronoun; verbIndex = subjectIndex + 1
            } else if que.normalized == "que", let noun = nounSubject(at: subjectIndex, in: tokens) {
                person = noun.person; verbIndex = noun.end
            } else {
                continue
            }
            guard verbIndex < tokens.count else { continue }

            // Look past ne and object pronouns: "avant que je ne parte", "pour que tu me le dises".
            let firstVerb = verbIndex
            while verbIndex < tokens.count - 1, verbIndex < firstVerb + 3,
                  Self.preverbalWords.contains(tokens[verbIndex].normalized), tokens[verbIndex].isAdjacentToNext {
                verbIndex += 1
            }
            let verbToken = tokens[verbIndex]
            guard !Self.preverbalWords.contains(verbToken.normalized), !verbToken.normalized.hasSuffix("'") else { continue }
            let readings = lexicon.conjugations(verbToken.normalized)
            guard !readings.isEmpty,
                  !readings.contains(where: { $0.codes.contains { $0.hasPrefix("sp") || $0.hasPrefix("si") } }) else { continue }
            let fixes = Set(readings.map { presentSubjunctive(of: $0.verb, person) })
            guard fixes.count == 1, let only = fixes.first, let fix = only, fix != verbToken.normalized else { continue }

            // "que je va" becomes "que j'aille", and "que j'" loses its elision before a consonant.
            let fixStartsWithVowel = fix.first.map { "aeiouyàâéèêëîïôûh".contains($0) } == true
            let changesElision = verbIndex == subjectIndex + 1
                && (subject.normalized == "je" && fixStartsWithVowel || subject.normalized == "j'" && !fixStartsWithVowel)
            let first = changesElision ? subjectIndex : verbIndex
            let replacement = !changesElision
                ? matchingCase(of: verbToken.text, fix)
                : subject.normalized == "je"
                    ? matchingCase(of: subject.text, "j'") + fix
                    : matchingCase(of: subject.text, "je") + " " + fix
            issues.append(issue(
                .subjunctive, .error, from: first, through: verbIndex, in: tokens,
                replacement: replacement,
                explanation: explanations.render(.subjunctive, ["trigger": trigger, "fix": fix]),
                source: "Subjunctive rule"
            ))
        }
        return issues
    }

    // MARK: - Object pronouns

    /// Verbs whose person is only ever a direct object: "je l'aide", never "je lui aide".
    private static let directOnlyVerbs: Set<String> = [
        "voir", "regarder", "aider", "appeler", "écouter", "attendre", "chercher", "inviter",
        "remercier", "connaître", "rencontrer", "aimer"
    ]

    /// Verbs whose person only ever comes after à: "je lui téléphone", never "je le téléphone".
    /// Verbs that take both, such as donner, dire or parler, are left out on purpose.
    private static let indirectOnlyVerbs: Set<String> = [
        "téléphoner", "ressembler", "sourire", "plaire", "obéir", "mentir"
    ]

    /// Words that can follow a direct-only verb when lui or leur before it is surely wrong.
    /// Any other word may be the thing in "je lui cherche un cadeau" or "je lui appelle un
    /// taxi", where lui is correct, so the rule stays silent.
    private static let wordsAfterDirectVerb: Set<String> = [
        "hier", "aujourd'hui", "demain", "souvent", "toujours", "encore", "déjà", "bien", "vraiment",
        "maintenant", "à", "au", "aux", "avec", "dans", "pour", "quand", "et", "mais", "parce", "si",
        "depuis", "pendant", "après", "avant", "chez", "en"
    ]

    /// Negation words that can follow avoir or the verb: "je ne l'ai pas vu".
    private static let negationWords: Set<String> = ["pas", "jamais", "plus"]

    /// Returns the verb at `index`, or the participle after avoir there, with its one lemma
    /// and the index of its last word. Returns nil when Lexique gives more than one lemma.
    private func objectVerb(at index: Int, in tokens: [Token]) -> (verb: String, end: Int)? {
        if Self.avoirTenses[tokens[index].normalized] != nil {
            guard tokens[index].isAdjacentToNext, index + 1 < tokens.count else { return nil }
            var position = index + 1
            if Self.negationWords.contains(tokens[position].normalized), tokens[position].isAdjacentToNext,
               position + 1 < tokens.count {
                position += 1
            }
            let verbs = Set(lexicon.participles(tokens[position].normalized).map(\.verb))
            guard verbs.count == 1, let verb = verbs.first else { return nil }
            return (verb, position)
        }
        let verbs = Set(lexicon.conjugations(tokens[index].normalized).map(\.verb))
        guard verbs.count == 1, let verb = verbs.first else { return nil }
        return (verb, index)
    }

    /// Whether nothing that could be the verb's own object follows the word at `index`: the
    /// clause ends, or a time word or preposition comes next, after at most one negation word.
    private func endsWithoutObject(at index: Int, in tokens: [Token]) -> Bool {
        var position = index
        if position + 1 < tokens.count, tokens[position].isAdjacentToNext,
           Self.negationWords.contains(tokens[position + 1].normalized) {
            position += 1
        }
        guard position + 1 < tokens.count, !tokens[position].endsClause else { return true }
        return tokens[position].isAdjacentToNext && Self.wordsAfterDirectVerb.contains(tokens[position + 1].normalized)
    }

    /// Flags lui or leur before a verb that takes a direct object ("je lui ai vu" → "je l'ai
    /// vu"), and le, la or les before a verb that takes à ("je le téléphone" → "je lui téléphone").
    ///
    /// Only a pronoun between a subject pronoun (and an optional ne) and the verb, or avoir and
    /// its participle, is judged, so "avec lui", "c'est lui" and "lui, il…" are never in doubt.
    /// Lui before a consonant could be le or la, so the learner picks between them.
    private func objectPronounIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) {
            let subject = tokens[index]
            guard Self.subjectPersons[subject.normalized] != nil, subject.isAdjacentToNext,
                  index == 0 || !tokens[index - 1].isAdjacentToNext
                    || !Self.notBeforeSubject.contains(tokens[index - 1].normalized) else { continue }
            var pronounIndex = index + 1
            if ["ne", "n'"].contains(tokens[pronounIndex].normalized), tokens[pronounIndex].isAdjacentToNext {
                pronounIndex += 1
            }
            guard pronounIndex + 1 < tokens.count else { continue }
            let pronoun = tokens[pronounIndex]
            let verbIndex = pronounIndex + 1
            guard ["le", "la", "l'", "les", "lui", "leur"].contains(pronoun.normalized), pronoun.isAdjacentToNext,
                  let (verb, end) = objectVerb(at: verbIndex, in: tokens) else { continue }
            let verbToken = tokens[verbIndex]
            let name = verb.prefix(1).uppercased() + verb.dropFirst()

            if ["lui", "leur"].contains(pronoun.normalized) {
                guard Self.directOnlyVerbs.contains(verb), endsWithoutObject(at: end, in: tokens) else { continue }
                let isSingular = pronoun.normalized == "lui"
                if isSingular && !verbToken.startsWithVowelOrH {
                    // "je lui regarde": him or her, so the learner chooses.
                    var question = issue(
                        .objectPronoun, .error, from: pronounIndex, through: verbIndex, in: tokens,
                        replacement: nil,
                        explanation: explanations.render(.objectPronounDirect, ["verb": name, "fix": "le or la"]),
                        source: "Object pronoun rule · Lexique"
                    )
                    question.choices = [("le", "him, or a masculine thing"), ("la", "her, or a feminine thing")].map {
                        Choice(text: matchingCase(of: pronoun.text, $0.0) + " " + verbToken.text, meaning: $0.1)
                    }
                    issues.append(question)
                    continue
                }
                let fix = isSingular ? "l'" : "les"
                issues.append(issue(
                    .objectPronoun, .error, from: pronounIndex, through: verbIndex, in: tokens,
                    replacement: matchingCase(of: pronoun.text, fix) + (isSingular ? "" : " ") + verbToken.text,
                    explanation: explanations.render(.objectPronounDirect, ["verb": name, "fix": fix]),
                    source: "Object pronoun rule · Lexique"
                ))
            } else if Self.indirectOnlyVerbs.contains(verb) {
                let fix = pronoun.normalized == "les" ? "leur" : "lui"
                issues.append(issue(
                    .objectPronoun, .error, from: pronounIndex, through: verbIndex, in: tokens,
                    replacement: matchingCase(of: pronoun.text, fix) + " " + verbToken.text,
                    explanation: explanations.render(.objectPronounIndirect, ["verb": name, "fix": fix]),
                    source: "Object pronoun rule · Lexique"
                ))
            }
        }
        return issues
    }

    // MARK: - Relative pronouns

    /// Subject pronouns that can't be an object right after qui. Nous and vous are left out,
    /// since "l'homme qui nous regarde" is correct.
    private static let subjectsOnly: Set<String> = ["je", "j'", "tu", "il", "elle", "on", "ils", "elles"]

    /// Nouns that a conjunction que often follows, as in "le fait que j'ai peur", where que
    /// is not a relative pronoun and dont would be wrong.
    private static let nounsBeforeConjunctionQue: Set<String> = [
        "fait", "idée", "impression", "sentiment", "preuve", "espoir", "certitude", "conviction",
        "nouvelle", "signe", "pensée", "crainte", "peur", "doute", "hypothèse", "possibilité",
        "chance", "risque", "temps", "moment", "jour", "façon", "manière", "point", "sorte",
        "confirmation", "annonce", "information", "garantie", "assurance", "promesse", "rumeur",
        "déclaration", "affirmation", "croyance", "sensation", "évidence", "constatation", "démonstration",
        "intuition", "crainte", "conclusion", "condition", "hypothèse"
    ]

    /// Avoir expressions whose noun takes de: "j'ai besoin de ce livre".
    private static let avoirDeNouns: Set<String> = ["besoin", "envie", "peur"]

    /// Reflexive verbs that take de, with the name the explanation gives each.
    private static let reflexiveDeVerbs: [String: String] = [
        "souvenir": "se souvenir", "occuper": "s'occuper", "servir": "se servir"
    ]

    /// Indirect pronouns that make parler mean "talk to someone about": "je t'ai parlé".
    private static let indirectPronouns: Set<String> = ["me", "m'", "te", "t'", "lui", "nous", "vous", "leur"]

    /// Words after which the de the verb needs is already there, as in "le livre que j'ai
    /// besoin de lire", where que is the object of lire.
    private static let wordsAfterDeVerb: Set<String> = ["de", "d'", "du", "des", "que", "qu'"]

    /// Whether the word at `index` is a noun after a determiner, as in "un ami" or "le livre".
    ///
    /// Where Lexique also lists the word as an adjective, the tagger must be sure it is a noun.
    /// Where it also lists a verb form, as livre (livrer), the article model has already ruled
    /// out "je le livre", so the tagger need only lean toward the noun.
    private func isNounAfterDeterminer(at index: Int, in text: TaggedText, mayEndSentence: Bool = false) -> Bool {
        let tokens = text.tokens
        guard index > 0, tokens[index - 1].isAdjacentToNext, mayEndSentence || tokens[index].isAdjacentToNext,
              Self.determiners[tokens[index - 1].normalized] != nil, !text.mayBePronoun[index - 1],
              tokens[index].text.first?.isLowercase == true,
              lexicon.noun(tokens[index].normalized) != nil else { return false }
        return (text.adjectiveProbability[index] == nil || text.isNoun(index, certainty: Self.tagCertainty))
            && (text.verbProbability[index] ?? 0) < 0.5
    }

    /// Flags qui before a subject pronoun after a noun, where the noun is the object and French
    /// needs que: "un ami qui je connais" → "que", "la photo qui tu as prise" → "que".
    ///
    /// After a preposition ("l'ami à qui je parle") or a verb ("je sais qui il est"), qui is
    /// correct, so the word before it must be a noun after a determiner.
    private func relativeQuiIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        var issues: [Issue] = []
        for index in tokens.indices.dropLast() where index >= 2 {
            let qui = tokens[index]
            let subject = tokens[index + 1]
            guard qui.normalized == "qui", qui.isAdjacentToNext, Self.subjectsOnly.contains(subject.normalized),
                  isNounAfterDeterminer(at: index - 1, in: text) else { continue }
            // "qui il" becomes "qu'il".
            let elides = subject.startsWithVowel
            let replacement = elides ? matchingCase(of: qui.text, "qu'") + subject.text : matchingCase(of: qui.text, "que")
            issues.append(issue(
                .relativePronoun, .error, from: index, through: elides ? index + 1 : index, in: tokens,
                replacement: replacement,
                explanation: explanations.render(.relativeQue, ["subject": subject.normalized == "j'" ? "je" : subject.normalized]),
                source: "Relative pronoun rule"
            ))
        }
        return issues
    }

    /// Returns the verb phrase that needs de after the subject at `subjectIndex`, such as
    /// "avoir besoin", with the index of its last word, or nil when there is none.
    private func deVerbPhrase(afterSubjectAt subjectIndex: Int, in tokens: [Token]) -> (phrase: String, end: Int)? {
        var position = subjectIndex + 1
        if position < tokens.count - 1, ["ne", "n'"].contains(tokens[position].normalized), tokens[position].isAdjacentToNext {
            position += 1
        }
        guard position < tokens.count - 1, tokens[position].isAdjacentToNext else { return nil }
        let word = tokens[position].normalized

        // Skips avoir or être and a negation word, returning the index of the word after them.
        func afterHelper(at index: Int) -> Int? {
            guard index < tokens.count - 1, tokens[index].isAdjacentToNext else { return nil }
            var next = index + 1
            if Self.negationWords.contains(tokens[next].normalized), tokens[next].isAdjacentToNext, next + 1 < tokens.count {
                next += 1
            }
            return next
        }

        // "que j'ai besoin", "que je n'ai pas envie"
        if Self.avoirTenses[word] != nil, let noun = afterHelper(at: position),
           Self.avoirDeNouns.contains(tokens[noun].normalized) {
            return ("avoir " + tokens[noun].normalized, noun)
        }
        // "que je me souviens", "que je me suis occupé"
        let subject = tokens[subjectIndex].normalized == "j'" ? "je" : tokens[subjectIndex].normalized
        if Self.reflexivePronouns[subject]?.contains(word) == true {
            let verbIndex = position + 1
            if let verb = lexicon.conjugations(tokens[verbIndex].normalized).first?.verb,
               lexicon.conjugations(tokens[verbIndex].normalized).allSatisfy({ $0.verb == verb }),
               let phrase = Self.reflexiveDeVerbs[verb] {
                return (phrase, verbIndex)
            }
            if isForm(tokens[verbIndex].normalized, of: "être"), let participle = afterHelper(at: verbIndex) {
                let verbs = Set(lexicon.participles(tokens[participle].normalized).map(\.verb))
                if verbs.count == 1, let verb = verbs.first, let phrase = Self.reflexiveDeVerbs[verb] {
                    return (phrase, participle)
                }
            }
        }
        // "que je t'ai parlé", "que je lui parle"
        if Self.indirectPronouns.contains(word) {
            let verbIndex = position + 1
            let readings = lexicon.conjugations(tokens[verbIndex].normalized)
            if !readings.isEmpty, readings.allSatisfy({ $0.verb == "parler" }) {
                return ("parler", verbIndex)
            }
            if Self.avoirTenses[tokens[verbIndex].normalized] != nil, let participle = afterHelper(at: verbIndex),
               tokens[participle].normalized == "parlé" {
                return ("parler", participle)
            }
        }
        return nil
    }

    /// Flags que where the verb after it takes de and French needs dont: "le livre que j'ai
    /// besoin" → "dont", "le livre que je t'ai parlé" → "dont".
    ///
    /// The list is closed: avoir besoin, avoir envie, avoir peur, se souvenir, s'occuper, se
    /// servir, and parler after an indirect pronoun. "La langue que je parle" has no indirect
    /// pronoun, so it stays silent. Que must follow a noun or ce, but not a noun such as fait
    /// that a conjunction que follows, and the rule is silent when de comes after the verb.
    private func relativeDontIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) where index >= 1 {
            let que = tokens[index]
            let subjectIndex = index + 1
            let antecedent = tokens[index - 1]
            // "de ce que je me souviens": the de is already there, before ce.
            let hasDeBeforeCe = index >= 2 && ["de", "d'"].contains(tokens[index - 2].normalized) && tokens[index - 2].isAdjacentToNext
            guard ["que", "qu'"].contains(que.normalized), que.isAdjacentToNext, tokens[subjectIndex].isAdjacentToNext,
                  Self.subjectPersons[tokens[subjectIndex].normalized] != nil,
                  ["ce", "celui", "celle", "ceux", "celles"].contains(antecedent.normalized) && antecedent.isAdjacentToNext
                    && !hasDeBeforeCe
                    || isNounAfterDeterminer(at: index - 1, in: text)
                    && !Self.nounsBeforeConjunctionQue.contains(antecedent.normalized),
                  let (phrase, end) = deVerbPhrase(afterSubjectAt: subjectIndex, in: tokens) else { continue }
            if end + 1 < tokens.count, tokens[end].isAdjacentToNext,
               Self.wordsAfterDeVerb.contains(tokens[end + 1].normalized) { continue }

            // "qu'il a besoin" becomes "dont il a besoin".
            let isElided = que.normalized == "qu'"
            let subject = tokens[subjectIndex]
            issues.append(issue(
                .relativePronoun, .error, from: index, through: isElided ? subjectIndex : index, in: tokens,
                replacement: matchingCase(of: que.text, "dont") + (isElided ? " " + subject.text : ""),
                explanation: explanations.render(.relativeDont, ["phrase": phrase]),
                source: "Relative pronoun rule"
            ))
        }
        return issues
    }

    // MARK: - Participle agreement with être

    /// The present and imperfect forms of être.
    private static let etreForms: Set<String> = [
        "suis", "es", "est", "sommes", "êtes", "sont", "étais", "était", "étions", "étiez", "étaient"
    ]

    /// What each subject settles about a participle after être: its gender, its number, or
    /// both. Vous can be one person or several, and "on est allés" is normal for "we", so
    /// neither settles anything and both are left out.
    private static let etreSubjectAgreement: [String: (gender: Gender?, number: GrammaticalNumber)] = [
        "il": (.masculine, .singular), "elle": (.feminine, .singular),
        "ils": (.masculine, .plural), "elles": (.feminine, .plural),
        "je": (nil, .singular), "j'": (nil, .singular), "tu": (nil, .singular), "nous": (nil, .plural)
    ]

    /// The number each third-person form of être marks, for checking a noun subject.
    private static let etreNumber: [String: GrammaticalNumber] = [
        "est": .singular, "était": .singular, "sont": .plural, "étaient": .plural
    ]

    /// Words that put a noun inside a phrase rather than make it the subject, as in
    /// "le chat de ma sœur est arrivé", where sœur isn't what arrived.
    private static let prepositions: Set<String> = [
        "de", "d'", "à", "en", "pour", "avec", "sans", "sur", "sous", "dans", "par",
        "chez", "entre", "vers", "contre", "après", "avant", "depuis", "pendant"
    ]

    /// Flags a past participle after être that doesn't agree with its subject:
    /// "elles sont allé" → "allées", "la fille est arrivé" → "arrivée".
    ///
    /// The subject is a pronoun right before être, or a determiner and a noun right
    /// before it, so "elle s'est lavé les mains" and "elle n'est pas allée" are left
    /// alone. Where the subject doesn't settle the gender (je, tu, nous, les enfants),
    /// the learner's own gender is kept.
    private func participleWithEtreIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        guard tokens.count >= 3 else { return issues }
        for index in 1..<(tokens.count - 1) {
            let auxiliary = tokens[index]
            let participle = tokens[index + 1]
            guard Self.etreForms.contains(auxiliary.normalized), auxiliary.isAdjacentToNext,
                  let subject = etreSubject(before: index, in: tokens) else { continue }
            let agreement = subject.agreement
            let readings = lexicon.participles(participle.normalized)
            guard let verb = readings.first?.verb, readings.allSatisfy({ $0.verb == verb }) else { continue }

            // A form that serves the subject's gender and number is correct; nil serves both.
            let serves = { (reading: Lexicon.Participle) in
                (agreement.gender == nil || reading.gender == nil || reading.gender == agreement.gender)
                    && (reading.number == nil || reading.number == agreement.number)
            }
            guard !readings.contains(where: serves) else { continue }

            // Keep the learner's gender where the subject doesn't settle it.
            let gender = agreement.gender ?? readings.first?.gender ?? .masculine
            guard let fix = lexicon.participle(of: verb, gender: gender, number: agreement.number),
                  fix != participle.normalized else { continue }
            issues.append(issue(
                .participle, .error, from: index + 1, through: index + 1, in: tokens,
                replacement: matchingCase(of: participle.text, fix),
                explanation: explanations.render(.participleWithEtre, ["subject": subject.name, "fix": fix]),
                source: "Participle rule · Lexique"
            ))
        }
        return issues
    }

    /// Returns the subject of the être form at `index` and what it settles about the
    /// participle, or nil when the words before it aren't a subject the rule can read.
    private func etreSubject(
        before index: Int,
        in tokens: [Token]
    ) -> (name: String, agreement: (gender: Gender?, number: GrammaticalNumber))? {
        // A subject pronoun right before être: "elles sont".
        let pronoun = tokens[index - 1]
        if let agreement = Self.etreSubjectAgreement[pronoun.normalized] {
            guard pronoun.isAdjacentToNext, !isCoordinated(tokens, subjectAt: index - 1) else { return nil }
            return (pronoun.normalized == "j'" ? "je" : pronoun.normalized, agreement)
        }

        // A determiner and a noun right before être: "la fille est", "les enfants sont".
        guard index >= 2, let number = Self.etreNumber[tokens[index].normalized] else { return nil }
        let determiner = tokens[index - 2]
        let noun = tokens[index - 1]
        guard determiner.isAdjacentToNext, noun.isAdjacentToNext,
              !["du", "au", "aux"].contains(determiner.normalized),
              let marked = Self.determiners[determiner.normalized],
              let entry = lexicon.noun(noun.normalized),
              !isCoordinated(tokens, subjectAt: index - 2) else { return nil }
        // "de la fête sont" puts the noun inside a phrase; "la fête sont" disagrees in number.
        if index >= 3, tokens[index - 3].isAdjacentToNext, Self.prepositions.contains(tokens[index - 3].normalized) { return nil }
        guard marked.number == nil || marked.number == number,
              entry.number == nil || entry.number == number else { return nil }
        // A determiner and noun that disagree on gender are the gender rule's to fix first.
        if let markedGender = marked.gender, let nounGender = entry.gender, markedGender != nounGender { return nil }
        let name = determiner.normalized + (determiner.normalized.hasSuffix("'") ? "" : " ") + noun.normalized
        return (name, (marked.gender ?? entry.gender, number))
    }

    // MARK: - Articles for things in general

    /// The verbs of liking, whose present forms Lexique supplies.
    private static let likingVerbs: Set<String> = ["aimer", "adorer", "détester", "préférer"]

    /// Words that can sit between the verb and its noun: "je n'aime pas le fromage", "j'aime bien le chocolat".
    private static let likingAdverbs: Set<String> = [
        "pas", "plus", "jamais", "beaucoup", "bien", "vraiment", "aussi", "surtout", "trop"
    ]

    /// Words Lexique also lists as nouns that follow these verbs without an article:
    /// adverbs ("j'aime bien"), pronouns ("j'aime ça"), time words, and family names
    /// used as names ("j'adore maman").
    private static let bareAfterLiking: Set<String> = [
        "bien", "mal", "pas", "plus", "moins", "mieux", "tout", "tous", "rien", "ça", "cela", "ceci",
        "trop", "assez", "beaucoup", "vraiment", "aussi", "surtout", "encore", "toujours", "jamais",
        "autant", "tellement", "demain", "hier", "aujourd'hui", "maintenant", "ici", "là", "maman", "papa"
    ]

    /// Flags a bare noun after aimer, adorer, détester or préférer, which French gives the
    /// definite article for things in general: "j'aime fromage" → "le fromage".
    ///
    /// The article comes from the noun's gender and number in Lexique, so a noun that serves
    /// both, a capitalised name ("j'aime Paris") and an infinitive ("j'aime nager") are skipped.
    /// So are nouns starting with h, where le hockey and l'hôtel differ in a way Lexique doesn't record.
    private func generalArticleIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast() {
            let verbToken = tokens[index]
            guard let verb = lexicon.conjugations(verbToken.normalized).first(where: { reading in
                      Self.likingVerbs.contains(reading.verb) && reading.codes.contains { $0.hasPrefix("ip") }
                  })?.verb, verbToken.isAdjacentToNext,
                  // "le fromage que j'aime est bon": the object came before, so the next word is the main verb.
                  !tokens[max(0, index - 2)..<index].contains(where: { ["que", "qu'"].contains($0.normalized) }) else { continue }
            // Look past one adverb: "je n'aime pas fromage", "j'aime bien chocolat".
            var nounIndex = index + 1
            if Self.likingAdverbs.contains(tokens[nounIndex].normalized), tokens[nounIndex].isAdjacentToNext, nounIndex + 1 < tokens.count {
                nounIndex += 1
            }
            let noun = tokens[nounIndex]
            let word = noun.normalized
            // "j'aime son chien": before a noun phrase, son is the possessive, not the noun for a sound.
            if word == "son", startsNounPhrase(after: nounIndex, in: tokens) { continue }
            guard !Self.bareAfterLiking.contains(word),
                  noun.text.first?.isUppercase == false,
                  word.first != "h",
                  // "j'aime dîner": an infinitive, even one that is also a noun, takes no article.
                  !lexicon.isInfinitive(word),
                  let entry = lexicon.noun(word) else { continue }

            let article: String
            switch (entry.gender, entry.number) {
            case (_, .plural?): article = "les "
            case (_, .singular?) where noun.startsWithVowel: article = "l'"
            case (.masculine?, .singular?): article = "le "
            case (.feminine?, .singular?): article = "la "
            default: continue
            }
            let fix = article + noun.text
            issues.append(issue(
                .article, .error, from: nounIndex, through: nounIndex, in: tokens,
                replacement: fix,
                explanation: explanations.render(.generalArticle, ["verb": verb, "fix": fix]),
                source: "Article rule · Lexique"
            ))
        }
        return issues
    }

    /// Whether a noun, or an adjective and then a noun, directly follows the word at `index`.
    private func startsNounPhrase(after index: Int, in tokens: [Token]) -> Bool {
        let next = index + 1
        guard next < tokens.count, tokens[index].isAdjacentToNext else { return false }
        if lexicon.noun(tokens[next].normalized) != nil { return true }
        return next + 1 < tokens.count && tokens[next].isAdjacentToNext
            && !lexicon.adjectiveLemmas(of: tokens[next].normalized).isEmpty
            && lexicon.noun(tokens[next + 1].normalized) != nil
    }

    // MARK: - Article and noun number

    /// Singular nouns that Lexique lists only as the plural of another word: une fois, not
    /// une foi, and le vers, the worm, not a plural of ver.
    private static let singularDespitePluralReading: Set<String> = ["fois", "vers"]

    /// Returns the noun readings of the singular a plural form comes from: montage for
    /// montages, journal for journaux.
    private func singulars(of plural: String) -> [(word: String, noun: Lexicon.Noun)] {
        var candidates: [String] = []
        if plural.hasSuffix("aux") { candidates += [String(plural.dropLast(3)) + "al", String(plural.dropLast(3)) + "ail"] }
        if plural.hasSuffix("s") || plural.hasSuffix("x") { candidates.append(String(plural.dropLast())) }
        return candidates.compactMap { word in
            guard let noun = lexicon.noun(word), noun.number != .plural else { return nil }
            return (word, noun)
        }
    }

    /// Whether a noun is surely plural: Lexique lists it only as a plural, and its singular
    /// is a noun whose gender fits.
    ///
    /// The gender check keeps out a singular noun that happens to share its spelling with
    /// another word's plural. Lexique gives cours both genders, since it's the masculine
    /// noun and the plural of the feminine cour, so "le cours" stays correct. A singular
    /// that takes both genders fits any plural, as enfant does enfants.
    func isSurelyPlural(_ word: String) -> Bool {
        guard let entry = lexicon.noun(word), entry.number == .plural,
              !Self.singularDespitePluralReading.contains(word) else { return false }
        return singulars(of: word).contains { $0.noun.gender == nil || $0.noun.gender == entry.gender }
    }

    // MARK: - Adjective agreement

    /// Flags an adjective directly after its noun that doesn't agree with it, as in
    /// "des pommes rouge".
    private func agreementIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        var issues: [Issue] = []
        guard tokens.count >= 3 else { return issues }
        for index in 0..<(tokens.count - 2) {
            let determiner = tokens[index]
            let noun = tokens[index + 1]
            let adjective = tokens[index + 2]
            guard let marked = Self.determiners[determiner.normalized],
                  determiner.isAdjacentToNext, noun.isAdjacentToNext,
                  !Self.superlativeMarkers.contains(noun.normalized),
                  let entry = lexicon.noun(noun.normalized) else { continue }
            // "je le porte tous les jours": le is a pronoun, so porte is a verb with no adjective.
            if text.mayBePronoun[index] { continue }
            // "une autre longue journée": autre is an adjective there, and longue goes with journée.
            if !lexicon.adjectiveLemmas(of: noun.normalized).isEmpty, index + 3 < tokens.count,
               adjective.isAdjacentToNext, lexicon.noun(tokens[index + 3].normalized) != nil { continue }

            let word = adjective.normalized
            // Past participles ("des pommes achetées") are verb forms with their own rules.
            guard !lexicon.isVerb(word), !Self.nonAgreeingAfterNoun.contains(word) else { continue }
            let lemmas = lexicon.adjectiveLemmas(of: word)
            guard lemmas.count == 1, let lemma = lemmas.first,
                  let gender = entry.gender ?? marked.gender,
                  let number = entry.number ?? marked.number,
                  let expected = lexicon.adjective(lemma: lemma, gender: gender, number: number),
                  expected != word else { continue }

            let readings = lexicon.readings(of: word, lemma: lemma)
            let key: ExplanationKey
            if readings.contains(where: { $0.number == number }) {
                key = .agreementGender
            } else if readings.contains(where: { $0.gender == gender }) {
                key = .agreementNumber
            } else {
                key = .agreementGenderAndNumber
            }

            issues.append(issue(
                .agreement, .error, from: index + 2, through: index + 2, in: tokens,
                replacement: matchingCase(of: adjective.text, expected),
                explanation: explanations.render(key, [
                    "noun": noun.text, "gender": gender.rawValue, "number": number.rawValue
                ]),
                source: "Agreement rule · Lexique"
            ))
        }
        return issues
    }

    // MARK: - Adjectives before the noun

    /// The common short adjectives that go before the noun: une bonne journée, mes nouvelles chaussures.
    private static let prenominalAdjectives: Set<String> = [
        "bon", "mauvais", "beau", "joli", "grand", "petit", "gros", "nouveau", "vieux", "jeune", "long",
        "premier", "dernier", "meilleur", "haut", "vrai"
    ]

    /// Of those, the ones that sound wrong after the noun in everyday French. Grand, jeune,
    /// vieux and long are left out, since "un homme grand" and "les cheveux longs" are right.
    private static let beforeTheNounOnly: Set<String> = ["bon", "mauvais", "beau", "joli", "nouveau", "petit"]

    /// Verbs that take a noun and then an adjective about it: "je trouve le film bon".
    private static let objectComplementVerbs: Set<String> = ["trouver", "rendre", "juger", "croire", "garder", "laisser"]

    /// The masculine forms used before a vowel: un bel ami, un nouvel appartement, un vieil homme.
    private static let beforeVowelForms: [String: String] = ["beau": "bel", "nouveau": "nouvel", "vieux": "vieil"]

    /// The form of a prenominal adjective that goes right before `noun`, or `nil` if Lexique doesn't list it.
    private func prenominalForm(of lemma: String, before noun: Token, gender: Gender, number: GrammaticalNumber) -> String? {
        if gender == .masculine, number == .singular, noun.startsWithVowelOrH, let form = Self.beforeVowelForms[lemma] {
            return form
        }
        return lemma == "bon" && gender == .masculine && number == .singular
            ? "bon" : lexicon.adjective(lemma: lemma, gender: gender, number: number)
    }

    /// Checks the short adjectives that go before the noun:
    ///
    /// - agreement before the noun: "mes nouveaux chaussures" → "nouvelles", "une autre jour" → "un autre";
    /// - bien where bon is meant: "une bien journée" → "une bonne journée";
    /// - one of them after the noun: "mes chaussures nouvelles" → "mes nouvelles chaussures" (a warning).
    private func prenominalAdjectiveIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        var issues: [Issue] = []
        guard tokens.count >= 3 else { return issues }
        for index in 0..<(tokens.count - 2) {
            let determiner = tokens[index]
            let middle = tokens[index + 1]
            let last = tokens[index + 2]
            guard let marked = Self.determiners[determiner.normalized], !text.mayBePronoun[index],
                  determiner.isAdjacentToNext, middle.isAdjacentToNext else { continue }

            // Determiner, adjective, noun.
            if let entry = lexicon.noun(last.normalized), !last.normalized.hasSuffix("'"),
               !Self.prepositions.contains(last.normalized), !["et", "ou", "que", "qui"].contains(last.normalized),
               Self.determiners[last.normalized] == nil, let gender = knownGender(of: last) ?? entry.gender,
               middle.normalized == "bien"
                || lexicon.adjectiveLemmas(of: middle.normalized).contains(where: { Self.prenominalAdjectives.contains($0) || $0 == "autre" }) {
                // The determiner's number wins: "la première fois", where fois is listed as plural.
                let number = marked.number ?? entry.number ?? .singular
                if middle.normalized == "bien", Self.indefiniteOrPossessive.contains(determiner.normalized),
                   lexicon.adjectiveLemmas(of: last.normalized).isEmpty,
                   let good = prenominalForm(of: "bon", before: last, gender: gender, number: number) {
                    issues.append(issue(
                        .wordChoice, .error, from: index + 1, through: index + 1, in: tokens,
                        replacement: good,
                        explanation: explanations.render(.wordChoice, [
                            "note": "Before a noun, good is bon (bonne, bons, bonnes); bien is the adverb, well.",
                            "fix": good
                        ]),
                        source: "Adjective rule · Lexique"
                    ))
                    continue
                }
                let lemmas = lexicon.adjectiveLemmas(of: middle.normalized)
                if let lemma = lemmas.first(where: { Self.prenominalAdjectives.contains($0) }) {
                    if let expected = prenominalForm(of: lemma, before: last, gender: gender, number: number),
                       expected != middle.normalized {
                        issues.append(issue(
                            .agreement, .error, from: index + 1, through: index + 1, in: tokens,
                            replacement: matchingCase(of: middle.text, expected),
                            explanation: explanations.render(.agreementGender, [
                                "noun": last.text, "gender": gender.rawValue, "number": number.rawValue
                            ]),
                            source: "Agreement rule · Lexique"
                        ))
                    }
                }
                // "des petits pain": a plural article and adjective need a plural noun.
                if marked.number == .plural, entry.number == .singular, !last.normalized.hasSuffix("s"),
                   !last.normalized.hasSuffix("x"), let plural = plural(of: last.normalized, gender: entry.gender) {
                    issues.append(issue(
                        .article, .error, from: index + 2, through: index + 2, in: tokens,
                        replacement: matchingCase(of: last.text, plural),
                        explanation: explanations.render(.articleNumberSingular, [
                            "article": determiner.normalized, "fix": determiner.normalized + " " + middle.text + " " + plural
                        ]),
                        source: "Article rule · Lexique"
                    ))
                    continue
                }
                // "une autre jour": the article must match the noun, past the adjective.
                if lemmas.contains(where: { Self.prenominalAdjectives.contains($0) || $0 == "autre" }),
                   number == .singular, let markedGender = marked.gender, markedGender != gender,
                   let fixed = Self.articlePairs[determiner.normalized] {
                    issues.append(issue(
                        .gender, .error, from: index, through: index, in: tokens,
                        replacement: matchingCase(of: determiner.text, fixed),
                        explanation: explanations.render(.articleGender, [
                            "noun": last.text, "gender": gender.rawValue, "article": fixed
                        ]),
                        source: "Gender rule · Lexique"
                    ))
                }
                continue
            }

            // Determiner, noun, adjective that belongs before it, judged only right after a
            // verb or a preposition: "j'ai vu un film nouveau", "avec l'équipe nouvelle". A bare
            // phrase, "une maison nouvelle", or a subject can put the adjective after for contrast.
            guard index > 0, tokens[index - 1].isAdjacentToNext,
                  lexicon.isVerb(tokens[index - 1].normalized) || !lexicon.participles(tokens[index - 1].normalized).isEmpty
                    || Self.prepositions.contains(tokens[index - 1].normalized),
                  lexicon.noun(middle.normalized) != nil,
                  !lexicon.adjectiveLemmas(of: middle.normalized).contains(where: { Self.prenominalAdjectives.contains($0) || $0 == "autre" }),
                  let gender = knownGender(of: middle) ?? lexicon.noun(middle.normalized)?.gender ?? marked.gender,
                  !lexicon.isVerb(last.normalized),
                  let lemma = lexicon.adjectiveLemmas(of: last.normalized).first(where: { Self.beforeTheNounOnly.contains($0) }),
                  last.endsClause || index + 3 == tokens.count
                    || (lexicon.noun(tokens[index + 3].normalized) == nil
                        // "des enfants petits et grands": a pair of adjectives stays after the noun.
                        && !["et", "ou", "mais", "que", "qu'"].contains(tokens[index + 3].normalized)),
                  !tokens[max(0, index - 2)..<index].contains(where: { token in
                      Self.objectComplementVerbs.contains { isForm(token.normalized, of: $0) }
                  }) else { continue }
            let number = lexicon.noun(middle.normalized)?.number ?? marked.number ?? .singular
            // An adjective that doesn't agree ("une maison nouveau") is the agreement rule's:
            // one fix at a time.
            guard lexicon.adjective(lemma: lemma, gender: gender, number: number) == last.normalized,
                  let form = prenominalForm(of: lemma, before: middle, gender: gender, number: number) else { continue }
            let article: String
            switch determiner.normalized {
            case "des": article = "de"
            case "l'": article = gender == .feminine ? "la" : "le"
            default: article = determiner.normalized
            }
            let phrase = article + " " + form + " " + middle.text
            issues.append(issue(
                .wordChoice, .warning, from: index, through: index + 2, in: tokens,
                replacement: matchingCase(of: determiner.text, phrase),
                explanation: explanations.render(.wordChoice, [
                    "note": "\(lemma.prefix(1).uppercased() + lemma.dropFirst()) is one of the short adjectives that go before the noun.",
                    "fix": phrase
                ]),
                source: "Adjective rule"
            ))
        }
        return issues
    }

    /// Determiners after which bien can only be a mistake for bon: "une bien journée".
    private static let indefiniteOrPossessive: Set<String> = [
        "un", "une", "des", "mon", "ma", "mes", "ton", "ta", "tes", "son", "sa", "ses", "notre", "votre", "leur"
    ]

    /// Each gendered article with its other-gender form, for a noun the adjective hides.
    private static let articlePairs: [String: String] = [
        "un": "une", "une": "un", "le": "la", "la": "le", "ce": "cette", "cette": "ce"
    ]

    // MARK: - Age

    /// Each present and imperfect form of être with the form of avoir in its person and tense.
    private static let etreToAvoir: [String: String] = [
        "suis": "ai", "es": "as", "est": "a", "sommes": "avons", "êtes": "avez", "sont": "ont",
        "étais": "avais", "était": "avait", "étions": "avions", "étiez": "aviez", "étaient": "avaient"
    ]

    /// The words French numbers are built from, so "vingt-cinq" and "trente et un" count.
    private static let numberWords: Set<String> = [
        "un", "une", "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix", "onze",
        "douze", "treize", "quatorze", "quinze", "seize", "vingt", "vingts", "trente", "quarante",
        "cinquante", "soixante", "cent", "cents", "et"
    ]

    /// Flags an age given with être, which copies English "I am 20": "je suis 20 ans" →
    /// "j'ai 20 ans", "mon frère est douze ans" → "a douze ans".
    ///
    /// The age is digits or number words right after être, then an or ans. The subject must be
    /// a subject pronoun or a determiner and noun, so "c'est vingt ans de travail" stays correct.
    private func ageIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropFirst().dropLast() {
            let etre = tokens[index]
            guard let avoir = Self.etreToAvoir[etre.normalized] else { continue }
            // The digits sit in the gap after être, since the tokenizer keeps only words.
            var years = index + 1
            if etre.gap.wholeMatch(of: /\s+\d+\s+/) == nil {
                guard etre.isAdjacentToNext else { continue }
                while years < tokens.count, tokens[years - 1].isAdjacentToNext,
                      tokens[years].normalized.split(separator: "-").allSatisfy({ Self.numberWords.contains(String($0)) }) {
                    years += 1
                }
                guard years > index + 1, years < tokens.count, tokens[years - 1].isAdjacentToNext else { continue }
            }
            guard years < tokens.count, ["an", "ans"].contains(tokens[years].normalized) else { continue }

            let subject = tokens[index - 1]
            guard subject.isAdjacentToNext else { continue }
            let isPronounSubject = Self.subjectPronouns.contains(subject.normalized)
            let isNounSubject = index >= 2 && tokens[index - 2].isAdjacentToNext
                && Self.determiners[tokens[index - 2].normalized] != nil && lexicon.noun(subject.normalized) != nil
            guard isPronounSubject || isNounSubject else { continue }

            // "je suis" becomes "j'ai": the subject elides before avoir.
            let isJe = subject.normalized == "je"
            let first = isJe ? index - 1 : index
            let replacement = isJe ? matchingCase(of: subject.text, "j'") + avoir : matchingCase(of: etre.text, avoir)
            var age = etre.gap
            for position in (index + 1)..<years { age += tokens[position].text + tokens[position].gap }
            let fix = (isJe ? "j'" : subject.normalized + " ") + avoir + age + tokens[years].text
            issues.append(issue(
                .avoirExpression, .error, from: first, through: index, in: tokens,
                replacement: replacement,
                explanation: explanations.render(.wordChoice, [
                    "note": "French gives an age with avoir: you have your years.", "fix": fix
                ]),
                source: "Word-choice rule"
            ))
        }
        return issues
    }

    /// Determiners that already give a noun its article, so an l' after them is one too many.
    private static let determinersBeforeAdjective: Set<String> = [
        "un", "une", "mon", "ma", "ton", "ta", "son", "sa", "notre", "votre", "leur", "ce", "cet", "cette"
    ]

    /// Flags a second article inside a noun phrase: "une nouvelle l'appli" → "une nouvelle
    /// appli". Only a determiner, then an adjective Lexique knows, then l' on the noun.
    private func doubledArticleIssues(in tokens: [Token]) -> [Issue] {
        tokens.indices.dropFirst(2).compactMap { index -> Issue? in
            guard tokens[index].normalized == "l'", index + 1 < tokens.count, tokens[index].isAdjacentToNext,
                  tokens[index - 1].isAdjacentToNext, tokens[index - 2].isAdjacentToNext,
                  Self.determinersBeforeAdjective.contains(tokens[index - 2].normalized),
                  !lexicon.adjectiveLemmas(of: tokens[index - 1].normalized).isEmpty else { return nil }
            let noun = tokens[index + 1]
            return issue(
                .article, .error, from: index, through: index + 1, in: tokens,
                replacement: noun.text,
                explanation: explanations.render(.doubledArticle, [
                    "determiner": tokens[index - 2].normalized, "fix": noun.text
                ]),
                source: "Determiner rule"
            )
        }
    }

    /// "Comme si, comme ça" → "comme ci, comme ça" (so-so). The look-alike list can't see
    /// it, since a phrase there can't span the comma, so this checks it directly: si right
    /// after comme, with comme ça next, whatever punctuation stands between, and the
    /// sentence ending there.
    private func commeCiIssues(in tokens: [Token]) -> [Issue] {
        tokens.indices.dropFirst().compactMap { index -> Issue? in
            guard tokens[index].normalized == "si", tokens[index - 1].normalized == "comme",
                  tokens[index - 1].isAdjacentToNext, index + 2 < tokens.count,
                  tokens[index + 1].normalized == "comme", tokens[index + 2].normalized == "ça",
                  // So-so ends its clause; "comme si, comme ça, il allait…" is "as if".
                  index + 3 == tokens.count || tokens[index + 2].endsSentence else { return nil }
            return issue(
                .lookAlike, .error, from: index, through: index, in: tokens,
                replacement: matchingCase(of: tokens[index].text, "ci"),
                explanation: explanations.render(.lookAlike, [
                    "note": "Comme ci, comme ça (so-so) is written with ci; si sounds the same but means if.",
                    "fix": "ci"
                ]),
                source: "Look-alike list"
            )
        }
    }

    // MARK: - Slips from real journal entries (Dec 2026)

    /// Quantity words that take plain de: "beaucoup de thé", "trop de travail".
    private static let plainDeQuantities: Set<String> = ["beaucoup", "trop", "assez", "peu", "tellement", "autant", "énormément"]

    /// Flags du, de la, de l' or des after a quantity word: "beaucoup du thé" → "beaucoup de thé".
    ///
    /// A warning, and silent when the noun goes on with que, qui, de and the like ("beaucoup
    /// des enfants de l'école"), after a verb that takes de ("parler beaucoup des vacances"),
    /// and where the participle rule or the word-choice list already speaks.
    private func quantityArticleIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices where index + 2 < tokens.count {
            let quantity = tokens[index]
            guard Self.plainDeQuantities.contains(quantity.normalized), quantity.isAdjacentToNext else { continue }
            var article = index + 1
            let first = tokens[article].normalized
            if first == "de", tokens[article].isAdjacentToNext, article + 2 < tokens.count,
               ["la", "l'"].contains(tokens[article + 1].normalized) {
                article += 1
            } else if !["du", "des"].contains(first) {
                continue
            }
            let noun = tokens[article + 1]
            guard tokens[article].isAdjacentToNext, noun.text.first?.isLowercase == true,
                  lexicon.noun(noun.normalized) != nil, !lexicon.isInfinitive(noun.normalized) || noun.normalized.contains("-"),
                  !["autres", "uns", "unes", "mêmes", "monde"].contains(noun.normalized) else { continue }
            // As a subject, "beaucoup des candidats ont réussi" can mean many of a known group.
            if first == "des", index == 0 || tokens[index - 1].endsClause { continue }
            // The participle rule judges "j'ai mangé beaucoup des pommes".
            if first == "des", index >= 2, Self.avoirTenses[tokens[index - 2].normalized] != nil,
               !lexicon.participles(tokens[index - 1].normalized).isEmpty { continue }
            if index >= 1, Self.verbsTakingDe.contains(where: { isForm(tokens[index - 1].normalized, of: $0) }) { continue }
            var next = article + 2
            if noun.isAdjacentToNext, next < tokens.count, !lexicon.adjectiveLemmas(of: tokens[next].normalized).isEmpty { next += 1 }
            if noun.isAdjacentToNext, next < tokens.count, Self.groupComplements.contains(tokens[next].normalized) { continue }
            let elides = noun.startsWithVowel
            issues.append(issue(
                .article, .warning, from: index + 1, through: elides ? article + 1 : article, in: tokens,
                replacement: elides ? "d'" + noun.text : "de",
                explanation: explanations.render(.quantityDe, ["quantity": quantity.normalized]),
                source: "Quantity rule"
            ))
        }
        return issues
    }

    /// The infinitive of a word that can only be a conjugated verb, or `nil`: "mange" → "manger".
    /// Nouns, adjectives, participles and infinitives are left alone.
    private func infinitiveOfFiniteVerb(_ token: Token) -> String? {
        let word = token.normalized
        guard token.text.first?.isLowercase == true, lexicon.noun(word) == nil, lexicon.adjectiveLemmas(of: word).isEmpty,
              lexicon.participles(word).isEmpty, !lexicon.isInfinitive(word) else { return nil }
        let readings = lexicon.conjugations(word)
        guard let verb = readings.first?.verb, readings.allSatisfy({ $0.verb == verb }) else { return nil }
        return verb
    }

    /// Flags a conjugated verb straight after de, pour or sans, which take the infinitive:
    /// "j'ai besoin de mange" → "de manger", "pour prépare" → "pour préparer".
    private func infinitiveAfterPrepositionIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast() where tokens[index].isAdjacentToNext {
            guard ["de", "d'", "pour", "sans"].contains(tokens[index].normalized),
                  let infinitive = infinitiveOfFiniteVerb(tokens[index + 1]) else { continue }
            // De before a vowel elides: "de écouter" is the elision rule's.
            if tokens[index].normalized == "de", infinitive.first.map({ "aeiouéèêh".contains($0) }) == true { continue }
            issues.append(issue(
                .conjugation, .error, from: index + 1, through: index + 1, in: tokens,
                replacement: infinitive,
                explanation: explanations.render(.wordChoice, [
                    "note": "After \(tokens[index].normalized == "d'" ? "de" : tokens[index].normalized), a verb stays in the infinitive.",
                    "fix": infinitive
                ]),
                source: "Infinitive rule · Lexique"
            ))
        }
        return issues
    }

    /// Verbs whose next verb is always an infinitive: "je peux courir", "il va pleuvoir".
    private static let modalVerbs: Set<String> = ["pouvoir", "vouloir", "devoir", "aller", "falloir", "savoir"]

    /// Words that can stand between the modal and its infinitive.
    private static let betweenModalAndVerb: Set<String> = ["pas", "plus", "jamais", "bien", "vraiment", "aussi", "toujours", "encore", "déjà"]

    /// Flags a participle or conjugated verb after pouvoir, vouloir, devoir, aller and falloir,
    /// which take the infinitive: "je ne peux pas couru" → "courir", "il va fait beau" → "faire".
    private func infinitiveAfterModalIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast() where tokens[index].isAdjacentToNext {
            let modal = tokens[index]
            // Puis is "then" far more often than a form of pouvoir.
            guard lexicon.noun(modal.normalized) == nil, !["a", "puis"].contains(modal.normalized),
                  lexicon.conjugations(modal.normalized).contains(where: { Self.modalVerbs.contains($0.verb) }) else { continue }
            var verb = index + 1
            while verb < tokens.count - 1, verb < index + 3, tokens[verb].isAdjacentToNext,
                  Self.betweenModalAndVerb.contains(tokens[verb].normalized) { verb += 1 }
            let token = tokens[verb]
            guard token.text.first?.isLowercase == true, !lexicon.isInfinitive(token.normalized),
                  !Self.preverbalWords.contains(token.normalized),
                  lexicon.noun(token.normalized) == nil else { continue }
            let infinitive: String
            let participles = lexicon.participles(token.normalized)
            if let first = participles.first?.verb, participles.allSatisfy({ $0.verb == first }),
               // Aller and savoir take an adjective-like participle less clearly: "ça va, fini".
               !(["aller", "savoir"].contains(where: { isForm(modal.normalized, of: $0) })
                 && !lexicon.adjectiveLemmas(of: token.normalized).isEmpty) {
                infinitive = first
            } else if let finite = infinitiveOfFiniteVerb(token), !Self.modalVerbs.contains(finite) {
                infinitive = finite
            } else {
                continue
            }
            issues.append(issue(
                .conjugation, .error, from: verb, through: verb, in: tokens,
                replacement: infinitive,
                explanation: explanations.render(.wordChoice, [
                    "note": "After a verb like pouvoir, vouloir, devoir or aller, the second verb stays in the infinitive.",
                    "fix": infinitive
                ]),
                source: "Infinitive rule · Lexique"
            ))
        }
        return issues
    }

    /// Verbs that introduce what someone thinks or says, which need que before a clause.
    private static let verbsBeforeQue: Set<String> = ["penser", "espérer", "croire", "dire", "trouver", "savoir"]

    /// Subjects that start the clause after one of those verbs.
    private static let clauseSubjects: Set<String> = ["il", "elle", "on", "ils", "elles", "je", "j'", "tu", "nous", "c'", "ce", "ça"]

    /// Flags a clause after penser, espérer, croire or dire with no que: "j'espère le match
    /// est bien" → "j'espère que le match", "je pense il pleut" → "je pense qu'il pleut".
    private func missingQueIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) where tokens[index].isAdjacentToNext {
            let verb = tokens[index]
            guard lexicon.noun(verb.normalized) == nil,
                  lexicon.conjugations(verb.normalized).contains(where: { Self.verbsBeforeQue.contains($0.verb) })
                    || lexicon.participles(verb.normalized).contains(where: { Self.verbsBeforeQue.contains($0.verb) })
            else { continue }
            let next = tokens[index + 1]
            var verbAt: Int?
            if Self.clauseSubjects.contains(next.normalized), next.normalized != "vous" {
                var at = index + 2
                if at < tokens.count - 1, ["ne", "n'"].contains(tokens[at].normalized) { at += 1 }
                verbAt = at
            } else if let subject = nounSubject(at: index + 1, in: tokens) {
                verbAt = subject.end
            }
            guard let at = verbAt, at < tokens.count, tokens[at - 1].isAdjacentToNext,
                  isOnlyFiniteVerb(tokens[at]) || ["est", "a", "sont", "ont", "va", "vont", "fait"].contains(tokens[at].normalized)
            else { continue }
            // "je sais tu es là" is flagged, but "dis-moi" and "je te dis" never reach here.
            let que = next.startsWithVowelOrH ? "qu'" : "que "
            let fix = verb.text + " " + que + next.text
            issues.append(issue(
                .wordChoice, .error, from: index, through: index + 1, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "A whole sentence after penser, espérer, croire or dire needs que first, though English can drop that.",
                    "fix": fix.lowercased()
                ]),
                source: "Que rule"
            ))
        }
        return issues
    }

    /// What parce que and an article become with à cause de: "parce que des allergies" → "à cause des allergies".
    private static let causeOfArticle: [String: String] = [
        "des": "des", "les": "des", "du": "du", "le": "du", "la": "de la", "l'": "de l'",
        "mon": "de mon", "ma": "de ma", "mes": "de mes", "ton": "de ton", "ta": "de ta", "tes": "de tes",
        "son": "de son", "sa": "de sa", "ses": "de ses", "notre": "de notre", "nos": "de nos",
        "votre": "de votre", "vos": "de vos", "leur": "de leur", "leurs": "de leurs",
        "un": "d'un", "une": "d'une", "ce": "de ce", "cette": "de cette", "ces": "de ces"
    ]

    /// Flags parce que before a noun with no verb after it: "parce que des allergies" →
    /// "à cause des allergies". Parce que needs a whole clause; à cause de takes a noun.
    private func parceQueBeforeNounIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(3) {
            guard tokens[index].normalized == "parce", tokens[index + 1].normalized == "que",
                  tokens[index].isAdjacentToNext, tokens[index + 1].isAdjacentToNext, tokens[index + 2].isAdjacentToNext,
                  let cause = Self.causeOfArticle[tokens[index + 2].normalized],
                  lexicon.noun(tokens[index + 3].normalized) != nil else { continue }
            var end = index + 3
            // Commas can set off an aside, "parce que le train, finalement, roulait", so the
            // search for a verb runs to the end of the sentence.
            while end < tokens.count - 1, !tokens[end].endsSentence { end += 1 }
            // Any word after the noun that could be a verb makes it a clause: "parce que la pluie tombe".
            guard index + 4 > end || !tokens[(index + 4)...end].contains(where: { !lexicon.conjugations($0.normalized).isEmpty })
            else { continue }
            let fix = matchingCase(of: tokens[index].text, "à cause " + cause)
            issues.append(issue(
                .wordChoice, .error, from: index, through: index + 2, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "Parce que needs a verb after it; before a noun alone, French says à cause de.",
                    "fix": fix.lowercased()
                ]),
                source: "Word-choice rule"
            ))
        }
        return issues
    }

    /// Feelings a thing gives you, written as the -ant adjective after c'est: "c'était amusant".
    private static let feelingAdjectives: [String: String] = [
        "amusé": "amusant", "amuse": "amusant", "intéressé": "intéressant", "intéresse": "intéressant",
        "fatigué": "fatigant", "déçu": "décevant", "stressé": "stressant", "épuisé": "épuisant",
        "passionné": "passionnant", "énervé": "énervant", "étonné": "étonnant", "surpris": "surprenant",
        "relaxé": "relaxant", "ennuyé": "ennuyeux", "ennuie": "ennuyeux"
    ]

    /// Flags a person's feeling after c'est or c'était, where the thing itself is meant:
    /// "c'était amusé" → "c'était amusant" (amusé is how you felt; amusant is what it was).
    private func feelingAdjectiveIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) where tokens[index].normalized == "c'" {
            guard ["est", "était", "sera", "serait"].contains(tokens[index + 1].normalized),
                  tokens[index].isAdjacentToNext, tokens[index + 1].isAdjacentToNext else { continue }
            var word = index + 2
            if word < tokens.count - 1, ["très", "vraiment", "trop", "si", "assez", "super"].contains(tokens[word].normalized),
               tokens[word].isAdjacentToNext { word += 1 }
            guard let fix = Self.feelingAdjectives[tokens[word].normalized] else { continue }
            issues.append(issue(
                .wordChoice, .error, from: word, through: word, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "\(tokens[word].normalized) is how a person feels; for what the thing was, French uses the -ant adjective.",
                    "fix": fix
                ]),
                source: "Word-choice rule"
            ))
        }
        return issues
    }

    /// Flags a comma after mais that belongs before it: "j'ai couru mais, c'était dur" →
    /// "j'ai couru, mais c'était dur". A warning: the comma goes before the linking word.
    private func commaAfterMaisIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropFirst().dropLast() {
            let previous = tokens[index - 1], mais = tokens[index]
            guard mais.normalized == "mais", previous.isAdjacentToNext, mais.gap.hasPrefix(","),
                  // "mais, bien sûr" and "non, mais, …" stay: only a clause with a subject after it counts.
                  Self.clauseSubjects.contains(tokens[index + 1].normalized) || tokens[index + 1].normalized == "vous"
            else { continue }
            let fix = previous.text + ", " + mais.text
            let explanation = explanations.render(.wordChoice, ["note": "The comma goes before mais, not after it.", "fix": fix])
            issues.append(Issue(
                kind: .wordChoice, severity: .warning,
                offset: previous.offset, length: mais.end + 1 - previous.offset,
                original: previous.text + previous.gap + mais.text + ",",
                replacement: fix,
                reason: explanation.reason, hint: explanation.hint, source: "Punctuation rule"
            ))
        }
        return issues
    }

    /// The reflexive pronoun for each subject.
    private static let reflexiveFor: [String: String] = [
        "je": "me", "j'": "me", "tu": "te", "il": "se", "elle": "se", "on": "se",
        "nous": "nous", "vous": "vous", "ils": "se", "elles": "se"
    ]

    /// The reflexive pronoun joined to a form of être: "me suis", "s'est", "t'es".
    private func reflexiveAndEtre(_ pronoun: String, _ etre: String) -> String {
        if ["me", "te", "se"].contains(pronoun), let first = etre.first, "eéêa".contains(first) {
            return String(pronoun.prefix(1)) + "'" + etre
        }
        return pronoun + " " + etre
    }

    /// Flags avoir with a reflexive verb: "j'ai me douche" → "je me suis douché". Reflexive
    /// verbs take être in the passé composé, and the pronoun goes before the helper.
    private func reflexiveWithAvoirIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(3) {
            let subject = tokens[index], avoir = tokens[index + 1], pronoun = tokens[index + 2], verbToken = tokens[index + 3]
            guard subject.isAdjacentToNext, avoir.isAdjacentToNext, pronoun.isAdjacentToNext,
                  let person = Self.subjectPersons[subject.normalized], Self.avoirTenses[avoir.normalized] == "ip",
                  lexicon.conjugate("avoir", "ip" + person) == avoir.normalized,
                  let reflexive = Self.reflexiveFor[subject.normalized],
                  [reflexive, String(reflexive.prefix(1)) + "'"].contains(pronoun.normalized),
                  !["nous", "vous"].contains(reflexive) else { continue }
            let word = verbToken.normalized
            let verb = lexicon.participles(word).first?.verb ?? (lexicon.isInfinitive(word) ? word : nil)
                ?? lexicon.conjugations(word).first?.verb
            guard let verb, lexicon.noun(word) == nil || !lexicon.conjugations(word).isEmpty,
                  let etre = lexicon.conjugate("être", "ip" + person) else { continue }
            let agreement = Self.subjectAgreement[subject.normalized] ?? (.masculine, .singular)
            guard let participle = lexicon.participle(of: verb, gender: agreement.gender, number: agreement.number) else { continue }
            let pronounText = subject.normalized == "j'" ? matchingCase(of: subject.text, "je") : subject.text
            let fix = pronounText + " " + reflexiveAndEtre(reflexive, etre) + " " + participle
            issues.append(issue(
                .auxiliary, .error, from: index, through: index + 3, in: tokens,
                replacement: fix,
                explanation: explanations.render(.reflexiveAuxiliary, ["fix": fix.lowercased()]),
                source: "Auxiliary rule · Lexique"
            ))
        }
        return issues
    }

    /// Flags an infinitive where a reflexive verb needs a conjugated form or a participle:
    /// "je me réveiller tôt" → "je me réveille", "je me suis réveiller" → "je me suis réveillé".
    private func reflexiveVerbFormIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) where opensClause(tokens, subjectAt: index) {
            let subject = tokens[index], pronoun = tokens[index + 1]
            guard subject.isAdjacentToNext, pronoun.isAdjacentToNext,
                  let person = Self.subjectPersons[subject.normalized],
                  let reflexive = Self.reflexiveFor[subject.normalized],
                  [reflexive, String(reflexive.prefix(1)) + "'"].contains(pronoun.normalized),
                  !["nous", "vous"].contains(reflexive) else { continue }
            var at = index + 2
            let etre = tokens[at]
            let afterEtre = lexicon.conjugations(etre.normalized).contains { $0.verb == "être" }
            if afterEtre {
                guard etre.isAdjacentToNext, at + 1 < tokens.count else { continue }
                at += 1
            }
            let word = tokens[at].normalized
            // After je me or elle se, "coucher" can only be the verb, though Lexique also lists the noun.
            guard word.hasSuffix("er"), lexicon.isInfinitive(word) else { continue }
            let fix: String
            if afterEtre {
                let agreement = Self.subjectAgreement[subject.normalized] ?? (.masculine, .singular)
                guard let participle = lexicon.participle(of: word, gender: agreement.gender, number: agreement.number) else { continue }
                fix = participle
            } else {
                guard let present = lexicon.conjugate(word, "ip" + person) else { continue }
                fix = present
            }
            issues.append(issue(
                .conjugation, .error, from: at, through: at, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": afterEtre
                        ? "After the helper, the verb is the past participle, ending in é."
                        : "Right after its subject, the verb is conjugated, not left in the infinitive.",
                    "fix": fix
                ]),
                source: "Conjugation rule · Lexique"
            ))
        }
        return issues
    }

    /// Flags a participle between ne and pas with no helper: "il ne plu pas" → "il n'a pas plu".
    private func negatedParticipleWithoutHelperIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(3) {
            let subject = tokens[index], ne = tokens[index + 1], participle = tokens[index + 2], pas = tokens[index + 3]
            guard subject.isAdjacentToNext, ne.isAdjacentToNext, participle.isAdjacentToNext,
                  let person = Self.subjectPersons[subject.normalized], ["ne", "n'"].contains(ne.normalized),
                  ["pas", "jamais", "plus", "rien"].contains(pas.normalized),
                  lexicon.conjugations(participle.normalized).isEmpty, lexicon.noun(participle.normalized) == nil,
                  let verb = participleVerb(participle.normalized) else { continue }
            let usesEtre = Self.etreVerbs.contains(verb)
            guard let helper = lexicon.conjugate(usesEtre ? "être" : "avoir", "ip" + person) else { continue }
            let fix = "n'" + helper + " " + pas.text + " " + participle.text
            issues.append(issue(
                .auxiliary, .error, from: index + 1, through: index + 3, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "The past needs its helper, and ne … pas goes around the helper.", "fix": fix
                ]),
                source: "Auxiliary rule · Lexique"
            ))
        }
        return issues
    }

    /// Adjectives that take de before an infinitive after c'est: "c'est bien de voir le soleil".
    private static let adjectivesTakingDe: Set<String> = [
        "bien", "bon", "important", "difficile", "facile", "agréable", "sympa", "super", "génial", "dur",
        "possible", "impossible", "nécessaire", "utile", "gentil", "intéressant", "amusant", "normal", "dommage", "mieux"
    ]

    /// Flags c'est and an adjective straight before an infinitive: "c'est bien voir le
    /// soleil" → "c'est bien de voir".
    private func cestAdjectiveInfinitiveIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(3) where tokens[index].normalized == "c'" {
            let adjective = tokens[index + 2], infinitive = tokens[index + 3]
            guard ["est", "était", "sera", "serait"].contains(tokens[index + 1].normalized),
                  tokens[index].isAdjacentToNext, tokens[index + 1].isAdjacentToNext, adjective.isAdjacentToNext,
                  Self.adjectivesTakingDe.contains(adjective.normalized),
                  lexicon.isInfinitive(infinitive.normalized), lexicon.noun(infinitive.normalized) == nil else { continue }
            let de = infinitive.startsWithVowelOrH ? "d'" : "de "
            let fix = adjective.text + " " + de + infinitive.text
            issues.append(issue(
                .preposition, .error, from: index + 2, through: index + 3, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "After c'est and an adjective, de comes before the infinitive.", "fix": fix
                ]),
                source: "Preposition rule"
            ))
        }
        return issues
    }

    /// Flags aller before a place with no à: "je suis allé la station-service" → "à la
    /// station-service", "je vais le parc" → "au parc". A pronoun before an infinitive
    /// ("je vais la voir") and a time ("il va le matin") are left alone.
    private func allerWithoutAIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) where tokens[index].isAdjacentToNext {
            let aller = tokens[index]
            guard lexicon.noun(aller.normalized) == nil, aller.normalized != "va" || index == 0 || tokens[index - 1].normalized != "ça",
                  lexicon.conjugations(aller.normalized).contains(where: { $0.verb == "aller" })
                    || lexicon.participles(aller.normalized).contains(where: { $0.verb == "aller" }) else { continue }
            let article = tokens[index + 1]
            let noun = tokens[index + 2]
            let mapped: String
            switch article.normalized {
            case "le": mapped = "au"
            case "les": mapped = "aux"
            case "la": mapped = "à la"
            case "l'": mapped = "à l'"
            default: continue
            }
            guard article.isAdjacentToNext, noun.text.first?.isLowercase == true,
                  lexicon.noun(noun.normalized) != nil, !lexicon.isInfinitive(noun.normalized) || noun.normalized.contains("-"),
                  !Self.timeWords.contains(noun.normalized), !lexicon.isVerb(noun.normalized) || noun.normalized.contains("-")
            else { continue }
            let fix = mapped + (article.normalized == "l'" ? "" : " ") + noun.text
            issues.append(issue(
                .preposition, .error, from: index + 1, through: index + 2, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "Aller needs à before the place you go to (à + le = au, à + les = aux).",
                    "fix": fix
                ]),
                source: "Preposition rule"
            ))
        }
        return issues
    }

    /// Flags main and dan written for mais and dans: "il y avait des nuages main il ne
    /// pleuvait pas" → "mais", "dan le soir" → "dans". Main stays when an article or a
    /// possessive comes before it ("ma main"), and only a clause after it counts.
    private func soundAlikeLinkIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast() where tokens[index].isAdjacentToNext {
            let token = tokens[index]
            let next = tokens[index + 1]
            let fix: String
            if token.text == "main", index > 0, !tokens[index - 1].endsClause,
               Self.determiners[tokens[index - 1].normalized] == nil,
               !["la", "une", "ma", "ta", "sa", "notre", "votre", "leur", "cette", "à", "en", "de", "d'"].contains(tokens[index - 1].normalized),
               Self.clauseSubjects.contains(next.normalized) || next.normalized == "vous" {
                fix = "mais"
            } else if token.normalized == "dan", token.text == "dan" || index == 0 || tokens[index - 1].endsClause,
                      ["le", "la", "les", "l'", "un", "une", "mon", "ma", "mes", "ce", "cette", "quarante", "deux", "trois", "cinq", "dix", "vingt", "trente"].contains(next.normalized),
                      index + 2 < tokens.count, next.isAdjacentToNext,
                      lexicon.noun(tokens[index + 2].normalized) != nil,
                      Self.numberWords.contains(next.normalized) || !lexicon.isVerb(tokens[index + 2].normalized) {
                fix = "dans"
            } else {
                continue
            }
            issues.append(issue(
                .lookAlike, .error, from: index, through: index, in: tokens,
                replacement: matchingCase(of: token.text, fix),
                explanation: explanations.render(.lookAlike, [
                    "note": fix == "mais" ? "La main is the hand; but is mais." : "In or within is dans, with an s.",
                    "fix": fix
                ]),
                source: "Look-alike list"
            ))
        }
        return issues
    }

    // MARK: - Negation

    /// Verbs whose object loses its article after a negative: "je ne mange pas de pain".
    ///
    /// Être keeps the article ("ce n'est pas du pain"), and verbs that take de, such as
    /// parler and jouer, aren't listed, since there du and des are de + le and de + les.
    /// Voir is left out too: it mostly takes specific things, as in "ils ne voyaient pas
    /// des choses qui me paraissaient évidentes".
    private static let negativeArticleVerbs = [
        "avoir", "manger", "boire", "acheter", "prendre", "vouloir", "faire", "trouver", "chercher", "porter",
        "attraper", "gagner", "recevoir", "perdre", "lire", "écrire"
    ]

    /// Object pronouns that can stand between ne and the verb: "je n'en mange pas", "il n'y a pas".
    private static let pronounsAfterNe: Set<String> = [
        "me", "m'", "te", "t'", "se", "s'", "le", "la", "l'", "les", "lui", "leur", "nous", "vous", "y", "en"
    ]

    /// Warns on un, une, du, de la, de l' or des after a negative, where French uses de:
    /// "je ne mange pas du pain" → "pas de pain", "il n'y a plus des croissants" → "plus de croissants".
    ///
    /// Only right after ne, a listed verb and pas, jamais or plus. Left alone: du tout, un
    /// seul, de la même façon, a word Lexique lists as an infinitive (the dû typo in "je n'ai
    /// pas du partir"), nouns starting with h, un or une after il y a, which means "not a
    /// single one" ("il n'y a pas un bruit"), and a contrast with mais later in the sentence
    /// ("je ne mange pas du pain, mais du riz"). It's a warning, since a specific une can
    /// keep its article: "les États qui n'avaient pas une limite".
    private func negativeArticleIssues(in tokens: [Token]) -> [Issue] {
        tokens.indices.dropFirst(2).compactMap { index -> Issue? in
            guard ["pas", "jamais", "plus"].contains(tokens[index].normalized), tokens[index].isAdjacentToNext,
                  index + 2 < tokens.count else { return nil }

            // In the passé composé the participle sits between pas and the article:
            // "nous n'avons pas attrapé des poissons" → "pas attrapé de poissons". Then the
            // participle names the verb, and avoir before pas is only its helper.
            var participle: String?
            if index + 3 < tokens.count, tokens[index + 1].isAdjacentToNext,
               let verb = participleVerb(tokens[index + 1].normalized),
               Self.negativeArticleVerbs.contains(verb), isForm(tokens[index - 1].normalized, of: "avoir") {
                participle = verb
            }

            // The article is one word, or de with la or l'.
            let first = index + 1 + (participle == nil ? 0 : 1)
            let article = tokens[first].normalized
            var last = first
            if article == "de", tokens[first].isAdjacentToNext, ["la", "l'"].contains(tokens[first + 1].normalized) {
                last = first + 1
            } else if !["un", "une", "du", "des"].contains(article) {
                return nil
            }
            let noun = last + 1
            guard noun < tokens.count, tokens[last].isAdjacentToNext else { return nil }
            let next = tokens[noun].normalized
            if article == "du", next == "tout" { return nil }
            if ["un", "une"].contains(article), ["seul", "seule"].contains(next) { return nil }
            // "Il n'a jamais pris une décision": in the passé composé only du, de la and des are
            // judged, since un and une there often mean "a single one".
            if participle != nil, ["un", "une"].contains(article) { return nil }
            if next == "même" || next.first == "h" || lexicon.isInfinitive(next) { return nil }

            // The verb, then any object pronouns, then ne.
            let verb = index - 1
            guard tokens[verb].isAdjacentToNext,
                  participle != nil || Self.negativeArticleVerbs.contains(where: { isForm(tokens[verb].normalized, of: $0) })
            else { return nil }
            var before = verb - 1
            var afterY = false
            while before >= 0, tokens[before].isAdjacentToNext, Self.pronounsAfterNe.contains(tokens[before].normalized) {
                afterY = afterY || tokens[before].normalized == "y"
                before -= 1
            }
            guard before >= 0, tokens[before].isAdjacentToNext, ["ne", "n'"].contains(tokens[before].normalized) else { return nil }
            if afterY, isForm(tokens[verb].normalized, of: "avoir"), ["un", "une"].contains(article) { return nil }

            // "Pas du pain, mais du riz" contrasts two things, and both keep their article.
            var later = noun
            while later + 1 < tokens.count, !tokens[later].gap.contains(where: { ".!?…\n".contains($0) }) {
                later += 1
                if tokens[later].normalized == "mais" { return nil }
            }

            let articleText = last > first ? "de " + tokens[last].normalized : article
            let fix = (tokens[noun].startsWithVowel ? "d'" : "de ") + tokens[noun].text
            return issue(
                .article, .warning, from: first, through: noun, in: tokens,
                replacement: matchingCase(of: tokens[first].text, fix),
                explanation: explanations.render(
                    .negativeArticle, ["article": articleText, "negation": tokens[index].normalized, "fix": fix]
                ),
                source: "Negative article rule · won't block play"
            )
        }
    }

    /// Warns on "il dort plus" at the end of a clause, where written French means
    /// "no longer" only with ne.
    private func negationIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        guard tokens.count >= 3 else { return issues }
        for index in 0..<(tokens.count - 2) {
            let subject = tokens[index]
            let verb = tokens[index + 1]
            let plus = tokens[index + 2]
            guard Self.subjectPronouns.contains(subject.normalized),
                  lexicon.isVerb(verb.normalized), plus.normalized == "plus",
                  subject.isAdjacentToNext, verb.isAdjacentToNext,
                  // "plus tard" or "plus que moi" mean later and more; only a bare plus is ambiguous.
                  index + 3 == tokens.count || plus.endsClause,
                  // Mute and aspirated h decide between n' and ne; skip rather than guess.
                  verb.normalized.first != "h" else { continue }

            let negated = verb.startsWithVowel ? "n'" + verb.text : "ne " + verb.text
            let start: Int
            let replacement: String
            if subject.normalized == "j'" {
                // "j'aime plus" becomes "je n'aime plus": the subject loses its elision.
                start = index
                replacement = matchingCase(of: subject.text, "je") + " " + negated + verb.gap + plus.text
            } else {
                start = index + 1
                replacement = negated + verb.gap + plus.text
            }
            let corrected = (subject.normalized == "j'" ? "je" : subject.normalized) + " " + negated.lowercased() + " plus"

            issues.append(issue(
                .negation, .warning, from: start, through: index + 2, in: tokens,
                replacement: replacement,
                explanation: explanations.render(.negation, ["corrected": corrected]),
                source: "Negation rule · won't block play"
            ))
        }
        return issues
    }

    // MARK: - Listed phrases

    /// Flags each listed phrase of one kind: look-alikes such as "comment cava" and English
    /// patterns such as "je suis faim" are errors, idioms are suggestions, and meaning
    /// questions ask which wording the learner meant. Each entry is wrong (or worth a
    /// question) wherever it appears, apart from its listed exceptions.
    private func patternIssues(
        in text: TaggedText,
        list: (kind: PhrasePattern.Kind, entries: [PhrasePattern], trie: PhraseTrie)
    ) -> [Issue] {
        let tokens = text.tokens
        return list.trie.matches(in: tokens, keys: { patternKeys(at: $0, in: text) }).compactMap { match in
            let entry = list.entries[match.entry]
            guard allowsMatch(match, in: tokens, entry: entry) else { return nil }
            if list.kind == .meaning {
                let last = match.start + match.length - 1
                var question = issue(
                    .meaning, .suggestion, from: match.start, through: last, in: tokens,
                    replacement: nil,
                    explanation: explanations.render(.meaning, ["note": entry.note]),
                    source: "Meaning list"
                )
                let first = tokens[match.start].text
                question.choices = (entry.choices ?? []).map { choice in
                    let wording = renderedFix(choice.text, for: entry, match: match, in: tokens) ?? choice.text
                    return Choice(text: matchingCase(of: first, wording), meaning: choice.meaning)
                }
                return question
            }
            guard let fix = entry.fix,
                  let rendered = renderedFix(fix, for: entry, match: match, in: tokens) else { return nil }
            let (first, elision) = elided(rendered, before: match.start, in: tokens)
            let (contractedLast, contraction) = contracted(elision, after: match.start + match.length - 1, in: tokens)
            let (last, replacement) = elidedEnding(contraction, after: contractedLast, in: tokens)
            let caseMatched = matchingCase(of: tokens[first].text, replacement)
            switch list.kind {
            case .lookAlike, .wordChoice:
                let isLookAlike = list.kind == .lookAlike
                let kind: IssueKind = isLookAlike ? .lookAlike : entry.swapsEtreForAvoir ? .avoirExpression : .wordChoice
                return issue(
                    kind, .error, from: first, through: last, in: tokens,
                    replacement: caseMatched,
                    explanation: explanations.render(isLookAlike ? .lookAlike : .wordChoice, ["note": entry.note, "fix": replacement]),
                    source: isLookAlike ? "Look-alike list" : "Word-choice list"
                )
            case .preposition:
                return issue(
                    .preposition, .error, from: first, through: last, in: tokens,
                    replacement: caseMatched,
                    explanation: explanations.render(.preposition, ["note": entry.note, "fix": replacement]),
                    source: "Preposition list"
                )
            case .idiom, .meaning:
                return issue(
                    .idiom, .suggestion, from: first, through: last, in: tokens,
                    replacement: caseMatched,
                    explanation: explanations.render(.idiom, ["suggestion": replacement, "note": entry.note]),
                    source: "Idiom list"
                )
            }
        }
    }

    /// Returns every pattern word token `index` can stand for: itself, each `$class` that lists
    /// it, and `@verb` and `@verb:tense` for each verb Lexique says it is a form of, unless the
    /// tagger is sure it's a noun here, as demande in "la demande sur le site".
    private func patternKeys(at index: Int, in text: TaggedText) -> [String] {
        let word = text.tokens[index].normalized
        var keys = [word] + patterns.classKeys(of: word)
        guard !text.isNounNotVerb(index, certainty: Self.tagCertainty) else { return keys }
        for reading in lexicon.conjugations(word) {
            keys.append("@" + reading.verb)
            keys += reading.codes.map { "@\(reading.verb):\($0.prefix(2))" }
        }
        for reading in lexicon.participles(word) {
            keys += ["@" + reading.verb, "@\(reading.verb):pp"]
        }
        if lexicon.isInfinitive(word) {
            keys += ["@" + word, "@\(word):inf"]
        }
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }
    }

    /// Fills a fix's `@verb` and `$class` words from the learner's own words, or returns
    /// `nil` when Lexique has no form of the new verb for the learner's person and tense.
    private func renderedFix(_ fix: String, for entry: PhrasePattern, match: PhraseTrie.Match, in tokens: [Token]) -> String? {
        let pattern = entry.matchWords
        let classTokens = pattern.indices.filter { pattern[$0].hasPrefix("$") }.map { tokens[match.start + $0] }
        let verbPosition = pattern.firstIndex { $0.hasPrefix("@") }
        var nextClass = 0
        var words: [String] = []
        for word in fix.split(separator: " ").map(String.init) {
            if word.hasPrefix("$") {
                guard nextClass < classTokens.count else { return nil }
                let token = classTokens[nextClass]
                // "Deux ans il y a" → "Il y a deux ans": a word that leaves the front of the
                // phrase loses its capital, which matchingCase gives back to the new first word.
                let movesOffFront = !words.isEmpty && token.offset == tokens[match.start].offset
                words.append(movesOffFront ? token.text.lowercased() : token.text)
                nextClass += 1
            } else if word.hasPrefix("@"), let verbPosition {
                let token = tokens[match.start + verbPosition]
                let source = Self.lemma(of: pattern[verbPosition])
                let target = Self.lemma(of: word)
                if source == target {
                    words.append(token.text)
                } else {
                    guard let form = inflect(token.normalized, of: source, as: target, at: match.start + verbPosition, in: tokens) else { return nil }
                    words.append(form)
                }
            } else {
                words.append(word)
            }
        }
        return words.joined(separator: " ")
    }

    /// The verb a `@verb` or `@verb:ip` pattern word names.
    private static func lemma(of patternWord: String) -> String {
        String(patternWord.dropFirst().prefix { $0 != ":" })
    }

    /// Returns `target` in the person and tense of `form`, a form of `source`: "fait" of faire
    /// becomes "prend" of prendre, or "pris" after avoir.
    private func inflect(_ form: String, of source: String, as target: String, at index: Int, in tokens: [Token]) -> String? {
        if form == source, lexicon.isInfinitive(form) { return target }
        let participle = lexicon.participles(form).first { $0.verb == source }
        let conjugation = lexicon.conjugations(form).first { $0.verb == source }
        // "pris" is also a passé simple, which learners rarely mean; "fait" is also a
        // present, so it's a participle only after avoir or être.
        let everydayTense = conjugation?.codes.contains { code in Self.tensePriority.prefix(5).contains { code.hasPrefix($0) } } ?? false
        if let participle, !everydayTense || followsAuxiliary(index, in: tokens) {
            return lexicon.participle(of: target, gender: participle.gender ?? .masculine, number: participle.number ?? .singular)
        }
        guard let conjugation,
              let code = Self.tensePriority.lazy.compactMap({ tense in conjugation.codes.sorted().first { $0.hasPrefix(tense) } }).first
        else { return nil }
        return lexicon.conjugate(target, code)
    }

    /// Whether a form of avoir or être comes within three words before `index`, as in "j'ai
    /// fait" or "je n'ai pas fait".
    private func followsAuxiliary(_ index: Int, in tokens: [Token]) -> Bool {
        tokens[max(0, index - 3)..<index].contains { Self.avoirTenses[$0.normalized] != nil || Self.etreForms.contains($0.normalized) }
    }

    /// Adjusts je and j' before a fix whose first word changes: "je suis faim" becomes
    /// "j'ai faim", and "j'ai un bon temps" becomes "je passe un bon moment". Returns the
    /// first token the fix covers and its text.
    private func elided(_ replacement: String, before start: Int, in tokens: [Token]) -> (first: Int, text: String) {
        guard start > 0, tokens[start - 1].isAdjacentToNext, let initial = replacement.first else { return (start, replacement) }
        let subject = tokens[start - 1]
        let startsWithVowel = "aeiouyàâéèêëîïôûh".contains(initial)
        if subject.normalized == "je", startsWithVowel {
            return (start - 1, matchingCase(of: subject.text, "j'") + replacement)
        }
        if subject.normalized == "j'", !startsWithVowel {
            return (start - 1, matchingCase(of: subject.text, "je") + " " + replacement)
        }
        return (start, replacement)
    }

    /// Whether a trie match stands, given the words around it: some listed phrases are
    /// correct French after or before particular words.
    private func allowsMatch(_ match: PhraseTrie.Match, in tokens: [Token], entry: PhrasePattern) -> Bool {
        let start = match.start
        let end = start + match.length
        let before = start > 0 && tokens[start - 1].isAdjacentToNext ? tokens[start - 1].normalized : nil
        let after = end < tokens.count && tokens[end - 1].isAdjacentToNext ? tokens[end].normalized : nil
        // "il cava" is the verb caver, which is correct French.
        if let before, entry.unlessAfter?.contains(before) == true { return false }
        // A subject pronoun belongs to the verb after it, so "ce que j'aime du roman" checks
        // the word before j' too.
        if let before, Self.subjectPronouns.contains(before), start > 1, tokens[start - 2].isAdjacentToNext,
           entry.unlessAfter?.contains(tokens[start - 2].normalized) == true { return false }
        if let onlyAfter = entry.onlyAfter, !onlyAfter.contains(before ?? "") { return false }
        // "Pierre cava un trou": caver takes an object, so the phrase is correct here.
        if let after, entry.unlessBefore?.contains(after) == true { return false }
        // "j'ai amusé au match" is wrong, but "j'ai amusé Marie" has an object: the phrase
        // stands only at the end of a clause or before one of the listed words.
        if let onlyBefore = entry.onlyBefore, let after, !onlyBefore.contains(after) { return false }
        // "et tu ?" is wrong; "et tu vas bien" is correct French.
        if entry.onlyAtClauseEnd == true, end < tokens.count, !tokens[end - 1].endsClause { return false }
        // "je n'ai pas encore fini": only "not yet" makes sense, so the question would be noise.
        if entry.unlessBeforeParticiple == true, let after, !lexicon.participles(after).isEmpty { return false }
        // "essaie à faire" is wrong, but "essaie à Paris" says where.
        let infinitiveFollows = infinitiveFollows(end, in: tokens)
        if entry.onlyBeforeInfinitive == true, !infinitiveFollows { return false }
        // "j'attends pour voir" and "attendre pour en savoir" are correct; "j'attends pour le bus" copies "wait for".
        if entry.unlessBeforeInfinitive == true, infinitiveFollows { return false }
        return true
    }

    /// Whether an infinitive starts at token `index`, after at most one object pronoun, as in
    /// "pour voir" or "pour en savoir".
    private func infinitiveFollows(_ index: Int, in tokens: [Token]) -> Bool {
        guard index > 0, index < tokens.count, tokens[index - 1].isAdjacentToNext else { return false }
        if lexicon.isInfinitive(tokens[index].normalized) { return true }
        guard Self.preverbalWords.contains(tokens[index].normalized), tokens[index].isAdjacentToNext,
              index + 1 < tokens.count else { return false }
        return lexicon.isInfinitive(tokens[index + 1].normalized)
    }

    /// Contracts a fix that ends in à or de with a le or les right after the phrase, so
    /// "dépend sur le temps" becomes "dépend du temps" rather than "dépend de le temps".
    /// Returns the last token the fix covers and its text.
    private func contracted(_ replacement: String, after last: Int, in tokens: [Token]) -> (last: Int, text: String) {
        guard last + 1 < tokens.count, tokens[last].isAdjacentToNext else { return (last, replacement) }
        let words = replacement.split(separator: " ").map(String.init)
        guard let preposition = words.last,
              let contraction = Self.contractions[preposition + " " + tokens[last + 1].normalized],
              // "de le faire": le is a pronoun before an infinitive, and no contraction applies.
              last + 2 >= tokens.count || !lexicon.isInfinitive(tokens[last + 2].normalized) else { return (last, replacement) }
        return (last + 1, (words.dropLast() + [contraction]).joined(separator: " "))
    }

    /// Elides a fix that ends in de or que before a vowel sound right after the phrase, so
    /// "beaucoup des amis" becomes "beaucoup d'amis" rather than "beaucoup de amis".
    /// Returns the last token the fix covers and its text.
    private func elidedEnding(_ replacement: String, after last: Int, in tokens: [Token]) -> (last: Int, text: String) {
        var words = replacement.split(separator: " ").map(String.init)
        guard last + 1 < tokens.count, tokens[last].isAdjacentToNext, takesElision(tokens[last + 1]),
              let final = words.last, ["de", "que"].contains(final),
              let elided = Self.elisions[final] else { return (last, replacement) }
        words.removeLast()
        return (last + 1, (words + [elided + tokens[last + 1].text]).joined(separator: " "))
    }

    // MARK: - Countries

    /// Verbs of coming from somewhere, after which de before a country is about origin.
    private static let originVerbs = ["venir", "revenir", "rentrer", "arriver", "partir", "sortir", "retourner", "repartir"]

    /// Whether `word` is a conjugated form, participle or infinitive of `verb`.
    private func isForm(_ word: String, of verb: String) -> Bool {
        word == verb || lexicon.conjugations(word).contains { $0.verb == verb } || lexicon.participles(word).contains { $0.verb == verb }
    }

    /// Flags the wrong preposition before a country: "à France" → "en France", "en Canada"
    /// → "au Canada", "de Canada" → "du Canada". The country's article settles it: la and
    /// l' take en (de, d'), le takes au (du), and les takes aux (des).
    ///
    /// Only a capitalised name with no article of its own is judged, so "à la France" and
    /// "la chine" (porcelain) stay silent. Countries listed without an article, such as Cuba
    /// and Israël, vary in usage and are left alone.
    private func countryIssues(in tokens: [Token], countries: [(key: String, value: String)], trie: PhraseTrie) -> [Issue] {
        trie.matches(in: tokens).compactMap { match in
            let (name, article) = countries[match.entry]
            let start = match.start
            guard start > 0, tokens[start].text.first?.isUppercase == true,
                  tokens[start - 1].isAdjacentToNext, !article.isEmpty else { return nil }
            let preposition = tokens[start - 1]
            let isOrigin: Bool
            switch preposition.normalized {
            case "à", "en", "au", "aux", "dans": isOrigin = false
            case "de", "d'", "du", "des": isOrigin = true
            default: return nil
            }
            // "la République de Vanuatu", "Frédéric II de Danemark": after a noun, de can belong
            // to a fixed title, so a missing du or des counts only after a verb of coming.
            if isOrigin, ["de", "d'"].contains(preposition.normalized), ["le", "les"].contains(article),
               !(start >= 2 && Self.originVerbs.contains { isForm(tokens[start - 2].normalized, of: $0) }) { return nil }
            let expected: String
            let reason: String
            switch article {
            case "la":
                (expected, reason) = (isOrigin ? "de" : "en", "a feminine country")
            case "l'":
                (expected, reason) = (isOrigin ? "d'" : "en", "a country starting with a vowel")
            case "le":
                (expected, reason) = (isOrigin ? "du" : "au", "a masculine country")
            case "les":
                (expected, reason) = (isOrigin ? "des" : "aux", "a plural country")
            default:
                return nil
            }
            guard expected != preposition.normalized else { return nil }
            let last = start + match.length - 1
            var nameText = ""
            for index in start..<last { nameText += tokens[index].text + tokens[index].gap }
            nameText += tokens[last].text
            let fix = expected + (expected.hasSuffix("'") ? "" : " ") + nameText
            return issue(
                .preposition, .error, from: start - 1, through: last, in: tokens,
                replacement: matchingCase(of: preposition.text, fix),
                explanation: explanations.render(.placePreposition, ["place": name, "reason": reason, "fix": fix]),
                source: "Country list"
            )
        }
    }

    /// Nouns that keep la after en: "en la matière", "en la personne de", and "en la majeur", the key.
    private static let nounsAfterEnLa: Set<String> = ["matière", "personne", "majeur", "mineur"]

    /// Verbs after which en before an article is a mistake for dans.
    private static let placeVerbs = [
        "aller", "courir", "marcher", "habiter", "vivre", "voyager", "rester", "travailler",
        "venir", "partir", "arriver", "entrer", "jouer", "dormir", "manger", "lire"
    ]

    /// Flags en before le, la or les and a noun, where French uses dans: "en les montagnes".
    ///
    /// L' is left alone for "en l'air", and any -ant word for "en les voyant", where les is a
    /// pronoun. Only after a verb of movement, place or activity: "croire en la science",
    /// "consister en la direction" and "en la majeur" are correct.
    private func enArticleIssues(in tokens: [Token]) -> [Issue] {
        tokens.indices.dropLast(2).compactMap { index in
            let article = tokens[index + 1]
            let noun = tokens[index + 2]
            let word = noun.normalized
            guard tokens[index].normalized == "en", tokens[index].isAdjacentToNext, article.isAdjacentToNext,
                  ["le", "la", "les"].contains(article.normalized), noun.text.first?.isUppercase == false,
                  lexicon.noun(word) != nil, !Self.nounsAfterEnLa.contains(word), !word.hasSuffix("ant"),
                  index > 0, tokens[index - 1].isAdjacentToNext,
                  Self.placeVerbs.contains(where: { isForm(tokens[index - 1].normalized, of: $0) }) else { return nil }
            let fix = "dans " + article.text
            return issue(
                .preposition, .error, from: index, through: index + 1, in: tokens,
                replacement: matchingCase(of: tokens[index].text, fix),
                explanation: explanations.render(.enArticle, ["fix": fix]),
                source: "En + article rule"
            )
        }
    }

    /// Flags a place with no preposition after a subject and a form of aller or habiter:
    /// "je vais France" → "en France", "je vais Paris" → "à Paris".
    ///
    /// A bare city is judged after aller only, since "j'habite Paris" is correct French.
    /// The subject is required, so the cheer "Allez Marseille!" stays silent.
    private func missingPlacePrepositionIssues(
        in tokens: [Token],
        countries: [(key: String, value: String)],
        trie: PhraseTrie
    ) -> [Issue] {
        /// Whether the word at `index` follows a subject and a form of one of `verbs`.
        func followsSubjectAndVerb(_ index: Int, verbs: [String]) -> Bool {
            guard index >= 2, tokens[index - 1].isAdjacentToNext, tokens[index - 2].isAdjacentToNext,
                  Self.subjectPronouns.contains(tokens[index - 2].normalized) else { return false }
            return lexicon.conjugations(tokens[index - 1].normalized).contains { verbs.contains($0.verb) }
        }
        var issues: [Issue] = []
        var countryStarts = Set<Int>()
        for match in trie.matches(in: tokens) {
            let (name, article) = countries[match.entry]
            guard tokens[match.start].text.first?.isUppercase == true, !article.isEmpty,
                  let expected = ["la": "en", "l'": "en", "le": "au", "les": "aux"][article] else { continue }
            countryStarts.insert(match.start)
            guard followsSubjectAndVerb(match.start, verbs: ["aller", "habiter"]) else { continue }
            let last = match.start + match.length - 1
            var nameText = ""
            for index in match.start..<last { nameText += tokens[index].text + tokens[index].gap }
            nameText += tokens[last].text
            let reason = ["la": "a feminine country", "l'": "a country starting with a vowel",
                          "le": "a masculine country", "les": "a plural country"][article] ?? "a country"
            let fix = expected + " " + nameText
            issues.append(issue(
                .preposition, .error, from: match.start, through: last, in: tokens,
                replacement: fix,
                explanation: explanations.render(.placePreposition, ["place": name, "reason": reason, "fix": fix]),
                source: "Missing place rule"
            ))
        }
        for index in tokens.indices where !countryStarts.contains(index) {
            let place = tokens[index]
            guard place.text.first?.isUppercase == true, followsSubjectAndVerb(index, verbs: ["aller"]),
                  !Self.likingAdverbs.contains(place.normalized),
                  patterns.classKeys(of: place.normalized).isEmpty else { continue }
            let fix = "à " + place.text
            issues.append(issue(
                .preposition, .error, from: index, through: index, in: tokens,
                replacement: fix,
                explanation: explanations.render(.placePreposition, ["place": place.text, "reason": "a place name", "fix": fix]),
                source: "Missing place rule"
            ))
        }
        return issues
    }

    // MARK: - Numbers and times

    /// The tens that form compounds with et or a hyphen.
    private static let numberTens: Set<String> = ["vingt", "trente", "quarante", "cinquante", "soixante"]

    /// Two to nine, the units that join a ten with a hyphen.
    private static let numberUnits: Set<String> = ["deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf"]

    /// Single number words of two or more.
    private static let pluralNumbers: Set<String> = numberUnits.union(numberTens).union([
        "dix", "onze", "douze", "treize", "quatorze", "quinze", "seize", "cent", "mille"
    ])

    /// Whether the un or une at `index` belongs to a larger number: "vingt et un", "cent un".
    func isPartOfNumber(_ index: Int, in tokens: [Token]) -> Bool {
        guard ["un", "une"].contains(tokens[index].normalized), index > 0 else { return false }
        let previous = tokens[index - 1].normalized
        if ["cent", "cents", "mille"].contains(previous) { return true }
        guard previous == "et", index > 1 else { return false }
        return Self.numberTens.contains(tokens[index - 2].normalized) || tokens[index - 2].normalized == "mille"
    }

    /// Whether a hyphenated word names a number above two, such as dix-huit.
    private func isCompoundNumber(_ word: String) -> Bool {
        guard let first = word.split(separator: "-").first, word.contains("-") else { return false }
        return first == "dix" || Self.numberTens.contains(String(first)) || first == "quatre"
    }

    /// Flags how compound numbers join: "vingt et deux" → "vingt-deux", "vingt-un" →
    /// "vingt et un", "dix sept" → "dix-sept", "vingt deux" → "vingt-deux".
    private func numberWordIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for (index, token) in tokens.enumerated() {
            let word = token.normalized
            let parts = word.split(separator: "-").map(String.init)
            if parts.count == 2, Self.numberTens.contains(parts[0]), ["un", "une"].contains(parts[1]) {
                let fix = "\(parts[0]) et \(parts[1])"
                issues.append(numberIssue(from: index, through: index, in: tokens, fix: fix,
                                          note: "Before un or une, tens take et, with no hyphen."))
                continue
            }
            guard index + 1 < tokens.count, token.isAdjacentToNext else { continue }
            let next = tokens[index + 1].normalized
            if (word == "dix" && ["sept", "huit", "neuf"].contains(next))
                || (Self.numberTens.contains(word) && Self.numberUnits.contains(next)) {
                issues.append(numberIssue(from: index, through: index + 1, in: tokens, fix: "\(word)-\(next)",
                                          note: "Compound numbers take a hyphen."))
            } else if Self.numberTens.contains(word), next == "et", tokens[index + 1].isAdjacentToNext, index + 2 < tokens.count,
                      Self.numberUnits.contains(tokens[index + 2].normalized) {
                let fix = "\(word)-\(tokens[index + 2].normalized)"
                issues.append(numberIssue(from: index, through: index + 2, in: tokens, fix: fix,
                                          note: "Et only comes before un or une; other compounds take a hyphen."))
            }
        }
        return issues
    }

    /// Builds a numbers error whose fix keeps the first word's capital.
    private func numberIssue(from first: Int, through last: Int, in tokens: [Token], fix: String, note: String) -> Issue {
        let replacement = matchingCase(of: tokens[first].text, fix)
        return issue(
            .number, .error, from: first, through: last, in: tokens,
            replacement: replacement,
            explanation: explanations.render(.wordChoice, ["note": note, "fix": replacement]),
            source: "Number rule"
        )
    }

    /// Flags the un of "vingt et un" that doesn't match a known noun: "vingt et un heures" →
    /// "vingt et une heures".
    private func oneAgreementIssues(in text: TaggedText) -> [Issue] {
        let tokens = text.tokens
        return tokens.indices.dropLast().compactMap { index in
            let one = tokens[index]
            let noun = tokens[index + 1]
            let word = noun.normalized
            guard index > 1, tokens[index - 1].normalized == "et", Self.numberTens.contains(tokens[index - 2].normalized),
                  ["un", "une"].contains(one.normalized), one.isAdjacentToNext, noun.text.first?.isUppercase == false,
                  lexicon.adjectiveLemmas(of: word).isEmpty || text.isNoun(index + 1, certainty: Self.tagCertainty),
                  let gender = lexicon.noun(word)?.gender else { return nil }
            let expected = gender == .feminine ? "une" : "un"
            guard expected != one.normalized else { return nil }
            return issue(
                .number, .error, from: index, through: index + 1, in: tokens,
                replacement: expected + one.gap + noun.text,
                explanation: explanations.render(.articleGender, ["noun": noun.text, "gender": gender.rawValue, "article": expected]),
                source: "Number rule"
            )
        }
    }

    /// Flags heure after a number of two or more, in words or figures: "deux heure" → "deux heures".
    private func heureIssues(in tokens: [Token]) -> [Issue] {
        tokens.indices.dropFirst().compactMap { index in
            let previous = tokens[index - 1]
            guard tokens[index].normalized == "heure" else { return nil }
            let isWord = previous.isAdjacentToNext
                && (Self.pluralNumbers.contains(previous.normalized) || isCompoundNumber(previous.normalized))
            var isFigure = false
            if let match = previous.gap.firstMatch(of: /(\d+)\s*$/), let value = Int(match.output.1) { isFigure = value >= 2 }
            guard isWord || isFigure else { return nil }
            return numberIssue(from: index, through: index, in: tokens, fix: "heures", note: "Heure takes an s from deux upward.")
        }
    }

    /// Flags English time formats: "at 18h" → "à 18h", "6 pm" → "18h", and, as a warning
    /// because timetables do use it, "6:00" → "6h". Figures sit in the gaps between words.
    private func timeFormatIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for (index, token) in tokens.enumerated() {
            let word = token.normalized
            let numberFollows = index + 1 < tokens.count && token.isAdjacentToNext
                && Self.pluralNumbers.contains(tokens[index + 1].normalized)
            if word == "at", token.gap.firstMatch(of: /^\s*\d/) != nil || numberFollows {
                issues.append(numberIssue(from: index, through: index, in: tokens, fix: "à",
                                          note: "At is English; before a time, French says à."))
            }
            if ["pm", "am"].contains(word), index > 0,
               let match = tokens[index - 1].gap.firstMatch(of: /(\d{1,2})\s*$/),
               let hour = Int(match.output.1), (1...12).contains(hour) {
                let clock = word == "pm" ? (hour == 12 ? 12 : hour + 12) : (hour == 12 ? 0 : hour)
                let gap = tokens[index - 1].gap
                let figures = gap.distance(from: match.range.lowerBound, to: gap.endIndex)
                let fix = "\(clock)h"
                let explanation = explanations.render(.wordChoice, ["note": "French writes times on the 24-hour clock.", "fix": fix])
                issues.append(Issue(
                    kind: .number, severity: .error, offset: token.offset - figures, length: figures + token.text.count,
                    original: String(gap[match.range]) + token.text, replacement: fix,
                    reason: explanation.reason, hint: explanation.hint, source: "Time format rule"
                ))
            }
            // Only right after a time word: "Ct 4:12" is a citation and "2:00.531" a lap time.
            let timeWords: Set<String> = ["à", "vers", "dès", "avant", "après", "de"]
            for match in token.gap.matches(of: /(\d{1,2}):(\d{2})/) where timeWords.contains(word) {
                let gap = token.gap
                let before = match.range.lowerBound > gap.startIndex ? gap[gap.index(before: match.range.lowerBound)] : " "
                let after = match.range.upperBound < gap.endIndex ? gap[match.range.upperBound] : " "
                guard !before.isNumber, before != ":", !after.isNumber, after != ":",
                      gap[match.range.upperBound...].firstMatch(of: /^[.,]\d/) == nil,
                      let hour = Int(match.output.1), hour < 24, let minutes = Int(match.output.2), minutes < 60 else { continue }
                let fix = minutes == 0 ? "\(hour)h" : "\(hour)h\(match.output.2)"
                let explanation = explanations.render(.wordChoice, ["note": "In everyday French, times are written with h.", "fix": fix])
                issues.append(Issue(
                    kind: .number, severity: .warning,
                    offset: token.end + gap.distance(from: gap.startIndex, to: match.range.lowerBound),
                    length: match.output.0.count, original: String(match.output.0), replacement: fix,
                    reason: explanation.reason, hint: explanation.hint, source: "Time format rule"
                ))
            }
        }
        return issues
    }

    // MARK: - Et or est

    /// What each word means, shown when the learner is asked which one they meant.
    private static let etOrEstMeanings = ["et": "and: joins two things", "est": "is: as in il est grand"]

    /// Flags et written for est, or est for et, using the Quiver model. When the other
    /// word is almost certain it's an error with a fix; when the model only leans
    /// toward it, the learner is asked which word they meant.
    private func etOrEstIssues(in text: TaggedText) -> [Issue] {
        guard let etOrEstModel else { return [] }
        let tokens = text.tokens
        var issues: [Issue] = []
        for (index, token) in tokens.enumerated() {
            let written = token.normalized
            guard written == "et" || written == "est" else { continue }
            // "vingt et un" and "vingt et deux": the numbers rule judges et between number words.
            if written == "et", index > 0, index + 1 < tokens.count, Self.numberTens.contains(tokens[index - 1].normalized),
               (["un", "une", "onze", "dix"].contains(tokens[index + 1].normalized)
                || Self.numberUnits.contains(tokens[index + 1].normalized)) { continue }
            let other = written == "et" ? "est" : "et"
            let place = text.places[index]
            let words = text.sentences[place.sentence]
            let word = { (offset: Int) -> String? in
                words.indices.contains(place.index + offset) ? words[place.index + offset] : nil
            }
            let context = EtOrEstModel.Context(
                earlier: Array(words[..<place.index]),
                clauseStartsTwoBefore: word(-3).map(EtOrEstModel.endsClause) ?? true,
                beforePrevious: word(-2),
                previous: word(-1),
                next: word(1),
                afterNext: word(2),
                clauseEarlier: etOrEstModel.clauseBefore(words, place.index)
            )
            if written == "est", etOrEstModel.isOpenQuestion(context, lexicon: lexicon) { continue }
            if written == "est", estIsTheVerb(at: index, in: tokens) { continue }
            if written == "et", let fix = etShouldBeEst(at: index, in: tokens) {
                issues.append(issue(
                    .etOrEst, .error, from: index, through: index, in: tokens,
                    replacement: matchingCase(of: token.text, fix),
                    explanation: explanations.render(.etOrEst, ["fix": fix]),
                    source: "Et-or-est rule"
                ))
                continue
            }
            let est = etOrEstModel.estProbability(context, lexicon: lexicon)
            let otherLikelihood = other == "est" ? est : 1 - est
            let fix = matchingCase(of: token.text, other)
            if otherLikelihood >= Self.etOrEstCertainty, !etOrEstModel.canOnlyAsk(context, lexicon: lexicon) {
                issues.append(issue(
                    .etOrEst, .error, from: index, through: index, in: tokens,
                    replacement: fix,
                    explanation: explanations.render(.etOrEst, ["fix": other]),
                    source: "Quiver prediction · words around it"
                ))
            } else if otherLikelihood >= Self.etOrEstQuestion {
                var question = issue(
                    .meaning, .suggestion, from: index, through: index, in: tokens,
                    replacement: nil,
                    explanation: explanations.render(.meaning, ["note": "Et means and; est means is."]),
                    source: "Quiver prediction · words around it"
                )
                question.choices = [token.text, fix].map { Choice(text: $0, meaning: Self.etOrEstMeanings[$0.lowercased()] ?? "") }
                issues.append(question)
            }
        }
        return issues
    }

    /// Determiners that start a noun subject. Du, de la and des are left out, since they
    /// mostly start an object: "il mange du pain est du beurre" means et.
    private static let subjectStarters: Set<String> = [
        "le", "la", "l'", "les", "mon", "ma", "mes", "ton", "ta", "tes", "son", "sa", "ses",
        "notre", "votre", "nos", "vos", "leur", "leurs", "ce", "cet", "cette", "ces"
    ]

    /// Whether the word at `index` is a finite verb and nothing else.
    private func isOnlyFiniteVerb(_ token: Token) -> Bool {
        let word = token.normalized
        return !lexicon.conjugations(word).isEmpty && lexicon.participles(word).isEmpty
            && lexicon.noun(word) == nil && lexicon.adjectiveLemmas(of: word).isEmpty
    }

    /// Whether est at `index` is the clause's verb, so the model mustn't turn it into et:
    /// right after a noun subject ("j'espère le match est bien"), or after a subject with no
    /// verb yet ("la maison construite en 1900 est belle").
    private func estIsTheVerb(at index: Int, in tokens: [Token]) -> Bool {
        var start = index
        while start > 0, !tokens[start - 1].endsClause { start -= 1 }
        // A noun subject just before: determiner and noun, not after a preposition.
        if index >= 2, Self.subjectStarters.contains(tokens[index - 2].normalized),
           tokens[index - 2].isAdjacentToNext, tokens[index - 1].isAdjacentToNext,
           lexicon.noun(tokens[index - 1].normalized) != nil,
           index == 2 || !Self.prepositions.contains(tokens[index - 3].normalized) {
            return true
        }
        // A clause that opens with a noun subject and has no verb before est.
        guard start < index, Self.subjectStarters.contains(tokens[start].normalized),
              start + 1 < index, lexicon.noun(tokens[start + 1].normalized) != nil else { return false }
        return !tokens[(start + 1)..<index].contains { isOnlyFiniteVerb($0) || ["et", "est"].contains($0.normalized) }
    }

    /// Words after et that only make sense after est: "le dîner et à six heures", "il et très content".
    private static let afterEstOnly: Set<String> = [
        "à", "au", "aux", "en", "dans", "chez", "très", "trop", "si", "vraiment", "toujours", "déjà", "ici", "là", "prêt", "prête"
    ]

    /// Returns est when et at `index` stands where the clause's verb belongs: after a noun
    /// subject that opens the clause, before a place or a description, with no verb anywhere
    /// else in the clause. "Le dîner et à six heures" → "est".
    private func etShouldBeEst(at index: Int, in tokens: [Token]) -> String? {
        guard index >= 2, index + 1 < tokens.count, tokens[index].isAdjacentToNext,
              clauseCanStart(at: index - 2, in: tokens),
              Self.subjectStarters.contains(tokens[index - 2].normalized), tokens[index - 2].isAdjacentToNext,
              tokens[index - 1].isAdjacentToNext, lexicon.noun(tokens[index - 1].normalized) != nil else { return nil }
        let next = tokens[index + 1].normalized
        // "le café et chaud": chaud is listed as a noun too, but with no article it's the adjective.
        let describes = Self.afterEstOnly.contains(next)
            || (!lexicon.adjectiveLemmas(of: next).isEmpty && !lexicon.isVerb(next))
        guard describes else { return nil }
        var end = index + 1
        while end < tokens.count - 1, !tokens[end].endsClause { end += 1 }
        guard !tokens[(index + 1)...end].contains(where: isOnlyFiniteVerb) else { return nil }
        return "est"
    }

    // MARK: - Capital letters

    /// Abbreviations whose full stop doesn't end the sentence, as in "M. Dupont".
    private static let abbreviations: Set<String> = [
        "m", "mm", "mme", "mmes", "mlle", "mlles", "dr", "pr", "st", "ste",
        "etc", "cf", "ex", "p", "env", "av", "apr", "bd", "vs"
    ]

    /// Whether token `index` opens a sentence: the first word of the text, or the first
    /// after a full stop, question mark or exclamation mark and a space, or after a line
    /// break that no comma, colon or other mark holds open.
    ///
    /// Anything unusual between the words counts as no sentence start, so a closing
    /// quotation mark ("« Viens ! » dit-il"), an ellipsis, a list dash, a decimal
    /// ("3.5 euros") or a web address ("coquille.fr") never asks for a capital.
    private func opensSentence(_ index: Int, in tokens: [Token]) -> Bool {
        // Before the first word, only the very start of the text is known to be a sentence start.
        guard index > 0 else { return tokens[index].offset == 0 }
        let previous = tokens[index - 1]
        let gap = previous.gap
        guard gap.last?.isWhitespace == true else { return false }
        let marks = gap.filter { !$0.isWhitespace }
        guard let last = marks.last else { return gap.contains(where: \.isNewline) }
        guard ".!?".contains(last), !marks.hasSuffix("..") else { return false }
        if marks == "." {
            // An initial, as in "J. Dupont", or an abbreviation, as in "M. Dupont".
            if previous.text.count == 1, previous.text.first?.isUppercase == true { return false }
            if Self.abbreviations.contains(previous.normalized) { return false }
        }
        return true
    }

    /// Whether token `index` sits inside a sentence, after a word with nothing but spaces,
    /// a comma or a number between them, so a capital there can't come from punctuation,
    /// a quotation or a new line.
    private func isInsideSentence(_ index: Int, in tokens: [Token]) -> Bool {
        guard index > 0 else { return false }
        let gap = tokens[index - 1].gap
        return gap.allSatisfy { ($0.isWhitespace && !$0.isNewline) || $0 == "," || $0.isNumber }
    }

    /// Flags a sentence that starts with a lowercase letter, as in "il fait beau" → "Il".
    ///
    /// A word with a capital inside it, such as iPhone, is a brand written its own way
    /// and is left alone, and so is a word standing alone, such as a list item or a
    /// first word still being typed.
    private func sentenceCapitalIssues(in tokens: [Token]) -> [Issue] {
        tokens.indices.compactMap { index in
            let token = tokens[index]
            guard let first = token.text.first, first.isLowercase,
                  !token.text.dropFirst().contains(where: \.isUppercase),
                  opensSentence(index, in: tokens),
                  index + 1 < tokens.count, !opensSentence(index + 1, in: tokens) else { return nil }
            let fix = first.uppercased() + token.text.dropFirst()
            return issue(
                .capitalization, .warning, from: index, through: index, in: tokens,
                replacement: fix,
                explanation: explanations.render(.sentenceCapital, ["word": token.text, "fix": fix]),
                source: "Capital letter rule"
            )
        }
    }

    /// Days of the week, which French writes in lowercase.
    static let days: Set<String> = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]

    /// Months, which French writes in lowercase.
    private static let months: Set<String> = [
        "janvier", "février", "mars", "avril", "mai", "juin",
        "juillet", "août", "septembre", "octobre", "novembre", "décembre"
    ]

    /// Words before a month that show it's the month and not a name, as in "en mars"
    /// rather than "sur Mars" or "de Mars".
    private static let monthCues: Set<String> = ["en", "début", "fin", "mi", "mois", "depuis", "dès", "er", "jusqu'en"]

    /// Words after a day that make it a holiday's name, as in "Mardi gras" and "Vendredi saint".
    private static let holidayWords: Set<String> = ["gras", "saint", "saints"]

    /// Languages, which French writes in lowercase: "je parle anglais".
    private static let languages: Set<String> = [
        "français", "anglais", "espagnol", "allemand", "italien", "portugais", "chinois",
        "japonais", "coréen", "arabe", "russe", "néerlandais", "grec", "polonais", "suédois",
        "turc", "vietnamien", "hébreu", "latin", "hindi"
    ]

    /// Verbs whose object can be a language, as in "j'apprends le français".
    private static let languageVerbs = ["parler", "apprendre", "étudier", "enseigner", "comprendre", "traduire"]

    /// Words that can stand between a language verb and the language, as in "je ne parle pas bien le français".
    private static let languageVerbFillers: Set<String> = ["le", "l'", "pas", "bien", "mal", "un", "peu", "couramment", "aussi", "très"]

    /// Nouns after which de names a language, as in "un cours de français".
    private static let languageNouns: Set<String> = [
        "cours", "classe", "classes", "professeur", "professeure", "prof", "profs", "leçon", "leçons",
        "examen", "examens", "dictionnaire", "livre", "livres", "devoir", "devoirs", "exercice", "exercices"
    ]

    /// Nationality adjectives in the masculine singular. French capitalizes the noun for
    /// the people ("les Français") but never the adjective ("un ami français").
    private static let nationalityLemmas = [
        "américain", "anglais", "français", "canadien", "québécois", "espagnol", "allemand",
        "italien", "portugais", "chinois", "japonais", "coréen", "mexicain", "brésilien",
        "argentin", "russe", "belge", "suisse", "irlandais", "écossais", "australien", "indien",
        "marocain", "algérien", "tunisien", "sénégalais", "africain", "européen", "asiatique",
        "grec", "turc", "néerlandais", "hollandais", "polonais", "suédois", "norvégien", "danois",
        "vietnamien", "libanais", "égyptien", "haïtien", "cubain", "colombien", "péruvien",
        "chilien", "parisien", "britannique", "arabe"
    ]

    /// Every form of the nationality adjectives, masculine and feminine, singular and plural.
    private static let nationalityForms: Set<String> = {
        var forms: Set<String> = []
        for lemma in nationalityLemmas {
            switch lemma {
            case "grec": forms.formUnion(["grec", "grecs", "grecque", "grecques"])
            case "turc": forms.formUnion(["turc", "turcs", "turque", "turques"])
            case _ where lemma.hasSuffix("s"): forms.formUnion([lemma, lemma + "e", lemma + "es"])
            case _ where lemma.hasSuffix("ien"): forms.formUnion([lemma, lemma + "s", lemma + "ne", lemma + "nes"])
            case _ where lemma.hasSuffix("e"): forms.formUnion([lemma, lemma + "s"])
            default: forms.formUnion([lemma, lemma + "s", lemma + "e", lemma + "es"])
            }
        }
        return forms
    }()

    /// Words before a nationality that can't be the noun it describes, so "les Français"
    /// and "un Américain" keep their capital as the people.
    private static let nonNounsBeforeNationality: Set<String> = [
        "le", "la", "les", "l'", "un", "une", "des", "du", "de", "d'", "ce", "cet", "cette", "ces",
        "mon", "ton", "son", "ma", "ta", "sa", "mes", "tes", "ses", "notre", "votre", "leur",
        "nos", "vos", "leurs", "deux", "trois", "quelques", "plusieurs", "beaucoup", "aux", "au"
    ]

    /// Flags a capital that French doesn't use inside a sentence, in the places English
    /// speakers add one: days and months ("le Lundi"), languages ("je parle Anglais"),
    /// nationality adjectives ("un ami Américain", "il est Canadien") and je ("et Je").
    ///
    /// Every other capital inside a sentence is taken for a name, as the other rules
    /// take it, so this rule speaks only when the words around it rule a name out.
    private func lowercaseIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices where isInsideSentence(index, in: tokens) {
            let token = tokens[index]
            let letters = token.text.filter(\.isLetter)
            guard letters.first?.isUppercase == true,
                  !letters.dropFirst().contains(where: \.isUppercase) else { continue }
            let word = token.normalized
            let previous = tokens[index - 1]
            let next = index + 1 < tokens.count ? tokens[index + 1] : nil
            let key: ExplanationKey
            if word == "je" || word == "j'" {
                key = .lowercaseJe
            } else if Self.days.contains(word) {
                if let next, Self.holidayWords.contains(next.normalized) { continue }
                // "le lundi de Pâques" is a holiday's name.
                if let next, next.normalized == "de", index + 2 < tokens.count,
                   tokens[index + 2].text.first?.isUppercase == true { continue }
                key = .lowercaseDayOrMonth
            } else if Self.months.contains(word) {
                // "le 14 Juillet" is the national holiday and "Mai 68" the events of that year.
                if word == "juillet", previous.gap.contains("14") { continue }
                if word == "mai", token.gap.hasPrefix(" 68") { continue }
                let afterNumber = previous.gap.contains(where: \.isNumber)
                let beforeYear = token.gap.prefix(2).last?.isNumber == true
                guard afterNumber || beforeYear || Self.monthCues.contains(previous.normalized) else { continue }
                key = .lowercaseDayOrMonth
            } else if Self.languages.contains(word), isLanguagePosition(index, in: tokens) {
                key = .lowercaseLanguage
            } else if Self.nationalityForms.contains(word), describesNoun(at: index, in: tokens) {
                key = .lowercaseNationality
            } else {
                continue
            }
            let fix = token.text.lowercased()
            issues.append(issue(
                .capitalization, .warning, from: index, through: index, in: tokens,
                replacement: fix,
                explanation: explanations.render(key, ["word": token.text, "fix": fix]),
                source: "Capital letter rule"
            ))
        }
        return issues
    }

    /// Whether token `index` names a language: after en ("en français"), after a language
    /// verb ("je parle anglais", "j'apprends le français"), or after de following a word
    /// such as cours ("un cours de français").
    private func isLanguagePosition(_ index: Int, in tokens: [Token]) -> Bool {
        let previous = tokens[index - 1].normalized
        if previous == "en" { return true }
        if previous == "de" || previous == "d'" {
            return index >= 2 && Self.languageNouns.contains(tokens[index - 2].normalized)
        }
        var position = index - 1
        // Step back over at most three words such as le, pas and bien to reach the verb.
        while position > index - 4, position > 0, Self.languageVerbFillers.contains(tokens[position].normalized) {
            position -= 1
        }
        let word = tokens[position].normalized
        return Self.languageVerbs.contains { isForm(word, of: $0) }
    }

    /// Whether the nationality at token `index` is an adjective: right after a form of
    /// être ("il est Canadien") or right after a lowercase noun ("un ami Américain").
    /// After an article it's the people ("les Français"), and after a capital it's part
    /// of a name ("l'Alliance Française"), so both stay as written.
    private func describesNoun(at index: Int, in tokens: [Token]) -> Bool {
        let previous = tokens[index - 1]
        guard previous.text.first?.isLowercase == true, !Self.nonNounsBeforeNationality.contains(previous.normalized) else { return false }
        if isForm(previous.normalized, of: "être") { return true }
        return lexicon.noun(previous.normalized) != nil && !lexicon.isVerb(previous.normalized)
    }

    // MARK: - Helpers

    /// Builds an issue spanning tokens `first` through `last`, gaps included.
    func issue(
        _ kind: IssueKind,
        _ severity: Severity,
        from first: Int,
        through last: Int,
        in tokens: [Token],
        replacement: String?,
        explanation: Explanation,
        source: String
    ) -> Issue {
        var original = ""
        for index in first..<last {
            original += tokens[index].text + tokens[index].gap
        }
        original += tokens[last].text
        return Issue(
            kind: kind,
            severity: severity,
            offset: tokens[first].offset,
            length: tokens[last].end - tokens[first].offset,
            original: original,
            replacement: replacement,
            reason: explanation.reason,
            hint: explanation.hint,
            source: source
        )
    }

    /// Capitalizes `replacement` when `original` starts with a capital, as in "Le" → "La".
    func matchingCase(of original: String, _ replacement: String) -> String {
        guard let first = original.first, first.isUppercase else { return replacement }
        return replacement.prefix(1).uppercased() + replacement.dropFirst()
    }
}

// MARK: - Gap rules (Dec 17, 2026 corpus)

extension FrenchGrammar {

    // MARK: Subjects

    /// Determiners that can open a short noun subject, with the person they give the verb.
    private static let subjectDeterminers: [String: String] = [
        "le": "3s", "la": "3s", "l'": "3s", "un": "3s", "une": "3s", "ce": "3s", "cet": "3s", "cette": "3s",
        "mon": "3s", "ma": "3s", "ton": "3s", "ta": "3s", "son": "3s", "sa": "3s", "notre": "3s", "votre": "3s", "leur": "3s",
        "les": "3p", "des": "3p", "ces": "3p", "mes": "3p", "tes": "3p", "ses": "3p", "nos": "3p", "vos": "3p", "leurs": "3p"
    ]

    /// Reads a short noun subject at `index`, as "la mairie", "les résultats" or "la mise en
    /// œuvre": a determiner, a noun, and at most one complement with de or en. Returns the
    /// person the verb takes and the index of the word after the subject.
    func nounSubject(at index: Int, in tokens: [Token]) -> (person: String, end: Int)? {
        guard index + 2 < tokens.count, tokens[index].isAdjacentToNext,
              let person = Self.subjectDeterminers[tokens[index].normalized],
              tokens[index + 1].isAdjacentToNext, lexicon.noun(tokens[index + 1].normalized) != nil
        else { return nil }
        var end = index + 2
        // One complement: "la mise en œuvre", "le prix du billet".
        if end + 1 < tokens.count, ["de", "d'", "du", "des", "en"].contains(tokens[end].normalized), tokens[end].isAdjacentToNext {
            var noun = end + 1
            if Self.subjectDeterminers[tokens[noun].normalized] != nil, tokens[noun].isAdjacentToNext, noun + 1 < tokens.count { noun += 1 }
            if lexicon.noun(tokens[noun].normalized) != nil, tokens[noun].isAdjacentToNext {
                end = noun + 1
            }
        }
        guard end < tokens.count, tokens[end - 1].isAdjacentToNext else { return nil }
        return (person, end)
    }

    /// The index of the subject after the que at `index`: the next word, or the word after a
    /// short aside between commas, as in "il faut que, malgré les retards, nous puissions".
    func subjectAfterQue(at index: Int, in tokens: [Token]) -> Int? {
        let que = tokens[index]
        if que.isAdjacentToNext { return index + 1 < tokens.count ? index + 1 : nil }
        guard que.normalized == "que", TaggedText.mark(in: que.gap) == "," else { return nil }
        for position in (index + 1)..<min(index + 8, tokens.count - 1) where tokens[position].endsClause {
            return TaggedText.mark(in: tokens[position].gap) == "," ? position + 1 : nil
        }
        return nil
    }

    /// Steps past ne and object pronouns from `index` to the verb, at most two words.
    private func verbIndex(from index: Int, in tokens: [Token]) -> Int? {
        var verb = index
        while verb < tokens.count - 1, verb < index + 2,
              Self.preverbalWords.contains(tokens[verb].normalized), tokens[verb].isAdjacentToNext {
            verb += 1
        }
        guard verb < tokens.count, !Self.preverbalWords.contains(tokens[verb].normalized),
              !tokens[verb].normalized.hasSuffix("'") else { return nil }
        return verb
    }

    // MARK: Places

    /// Every region and city whose listings agree on a preposition, with that preposition and
    /// the reason the card gives. Countries are left to the country rule, and cities with an
    /// article of their own (à La Rochelle) are left alone.
    func regionAndCityPrepositions() -> [(name: String, preposition: String, reason: String)] {
        var seen: Set<String> = []
        var found: [(name: String, preposition: String, reason: String)] = []
        for place in places.places where place.kind != .country {
            guard places.countries[place.name] == nil, places.actionableNames.contains(place.name),
                  let preposition = place.preposition, ["à", "en", "au", "aux"].contains(preposition),
                  seen.insert(place.name).inserted else { continue }
            let reason: String
            switch (place.kind, preposition) {
            case (.city, _): reason = "a city"
            case (_, "au"): reason = "a masculine region or state"
            case (_, "aux"): reason = "a plural region or state"
            default: reason = place.article == "l'" ? "a region or state starting with a vowel" : "a feminine region or state"
            }
            found.append((place.name, preposition, reason))
        }
        return found.sorted { $0.name < $1.name }
    }

    /// Flags en, au or aux before a region or city that takes another: "en Chamonix" → "à
    /// Chamonix", "au Oregon" → "en Oregon". À is never judged, since "je parle à Virginie"
    /// is a person, not the state.
    func regionAndCityIssues(
        in tokens: [Token],
        places list: [(name: String, preposition: String, reason: String)],
        trie: PhraseTrie
    ) -> [Issue] {
        trie.matches(in: tokens).compactMap { match in
            let place = list[match.entry]
            let start = match.start
            guard start > 0, tokens[start].text.first?.isUppercase == true, tokens[start - 1].isAdjacentToNext else { return nil }
            let preposition = tokens[start - 1]
            guard ["en", "au", "aux"].contains(preposition.normalized), place.preposition != preposition.normalized else { return nil }
            let last = start + match.length - 1
            var nameText = ""
            for index in start..<last { nameText += tokens[index].text + tokens[index].gap }
            nameText += tokens[last].text
            let fix = place.preposition + " " + nameText
            return issue(
                .preposition, .error, from: start - 1, through: last, in: tokens,
                replacement: matchingCase(of: preposition.text, fix),
                explanation: explanations.render(.placePreposition, ["place": place.name, "reason": place.reason, "fix": fix]),
                source: "Place list"
            )
        }
    }

    // MARK: Tense

    /// Flags a present verb in a sentence that opens with hier or avant-hier and has no other
    /// past verb: "Hier, je fais du vélo" → "j'ai fait". Il is left to the weather rule, and
    /// verbs that take être, or either auxiliary, are left alone.
    func presentAfterPastAnchorIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for range in sentenceRanges(of: tokens) {
            var index = range.lowerBound
            guard index < range.upperBound, ["hier", "avant-hier"].contains(tokens[index].normalized) else { continue }
            let anchor = tokens[index].normalized
            index += 1
            if index < range.upperBound, ["soir", "matin", "après-midi"].contains(tokens[index].normalized) { index += 1 }
            let subjectIndex = index
            let verbIndex = index + 1
            guard verbIndex < range.upperBound, tokens[subjectIndex].isAdjacentToNext,
                  let person = Self.subjectPersons[tokens[subjectIndex].normalized],
                  !["il", "j'"].contains(tokens[subjectIndex].normalized),
                  !hasPastVerb(in: range, of: tokens),
                  !tokens[range].contains(where: { Self.presentMarkers.contains($0.normalized) }),
                  // "Hier, je marche dans la rue quand un homme m'aborde" is a narrative present,
                  // which tells a story in the present on purpose: a second event marks it.
                  !tokens[range].contains(where: { Self.narrativeLinks.contains($0.normalized) }),
                  let reading = onlyReading(of: tokens[verbIndex]),
                  reading.codes.contains("ip" + person),
                  !reading.codes.contains(where: { $0.hasPrefix("ii") || $0.hasPrefix("if") || $0.hasPrefix("cp") }),
                  !["être", "avoir"].contains(reading.verb),
                  !Self.etreVerbs.contains(reading.verb), !Self.eitherAuxiliaryVerbs.contains(reading.verb),
                  let auxiliary = lexicon.conjugate("avoir", "ip" + person),
                  let participle = lexicon.participle(of: reading.verb, gender: .masculine, number: .singular)
            else { continue }
            let subject = tokens[subjectIndex]
            let past = subject.normalized == "je" ? "j'" + auxiliary + " " + participle : subject.text + " " + auxiliary + " " + participle
            issues.append(issue(
                .tense, .error, from: subjectIndex, through: verbIndex, in: tokens,
                replacement: matchingCase(of: subject.text, past),
                explanation: explanations.render(.wordChoice, [
                    "note": "\(anchor.prefix(1).uppercased() + anchor.dropFirst()) puts this in the past, so a finished action takes the passé composé.",
                    "fix": past
                ]),
                source: "Past anchor rule · Lexique"
            ))
        }
        return issues
    }

    /// Words that join a second event to the first, which marks a story told in the present.
    private static let narrativeLinks: Set<String> = [
        "quand", "lorsque", "lorsqu'", "soudain", "puis", "alors", "tandis", "coup"
    ]

    /// Flags "il y a" with a duration right after a present verb, where French says depuis:
    /// "je télétravaille il y a trois ans" → "depuis trois ans".
    func ilYaWithPresentIssues(in tokens: [Token]) -> [Issue] {
        let numbers = Set(patterns.classes["number"] ?? [])
        let units = Set(patterns.classes["timeUnit"] ?? [])
        var issues: [Issue] = []
        guard tokens.count >= 7 else { return issues }
        for index in 1..<(tokens.count - 5) {
            guard tokens[index + 1].normalized == "il", tokens[index + 2].normalized == "y", tokens[index + 3].normalized == "a",
                  numbers.contains(tokens[index + 4].normalized), units.contains(tokens[index + 5].normalized),
                  (index - 1...index + 4).allSatisfy({ tokens[$0].isAdjacentToNext }),
                  Self.subjectPersons[tokens[index - 1].normalized] != nil,
                  let reading = onlyReading(of: tokens[index]),
                  reading.codes.contains(where: { $0.hasPrefix("ip") }),
                  !["être", "avoir"].contains(reading.verb) else { continue }
            issues.append(issue(
                .wordChoice, .error, from: index + 1, through: index + 3, in: tokens,
                replacement: matchingCase(of: tokens[index + 1].text, "depuis"),
                explanation: explanations.render(.wordChoice, [
                    "note": "Il y a says when something happened. For something that started then and is still going on, French uses depuis with the present.",
                    "fix": "depuis"
                ]),
                source: "Il y a or depuis rule"
            ))
        }
        return issues
    }

    /// Asks about "À demain," opening a sentence about tomorrow: "À demain, je vais courir"
    /// means "See you tomorrow, I'm going running". Demain alone means tomorrow.
    func farewellAsTimeIssues(in tokens: [Token]) -> [Issue] {
        sentenceRanges(of: tokens).compactMap { range in
            let start = range.lowerBound
            guard start + 3 < range.upperBound, tokens[start].normalized == "à", tokens[start].isAdjacentToNext,
                  tokens[start + 1].normalized == "demain", TaggedText.mark(in: tokens[start + 1].gap) == ",",
                  Self.subjectPersons[tokens[start + 2].normalized] != nil else { return nil }
            let verb = tokens[start + 3].normalized
            let isFuture = isForm(verb, of: "aller") || (onlyReading(of: tokens[start + 3])?.codes.allSatisfy { $0.hasPrefix("if") } ?? false)
            guard isFuture else { return nil }
            return issue(
                .meaning, .warning, from: start, through: start + 1, in: tokens,
                replacement: matchingCase(of: tokens[start].text, "demain"),
                explanation: explanations.render(.meaning, [
                    "note": "À demain is a goodbye, see you tomorrow. To say tomorrow, French says demain."
                ]),
                source: "Meaning rule"
            )
        }
    }

    /// Flags the conditional after quand or lorsque when the other clause is in the future:
    /// "nous réexaminerons le projet quand les résultats seraient disponibles" → "seront".
    func conditionalAfterQuandIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) {
            guard tokens[index].isAdjacentToNext, let trigger = quandTrigger(at: index, in: tokens) else { continue }
            let person: String
            let verb: Int
            if let clause = subjectAndVerb(at: index + 1, in: tokens) {
                person = clause.person; verb = clause.verb
            } else if let noun = nounSubject(at: index + 1, in: tokens), let found = verbIndex(from: noun.end, in: tokens) {
                person = noun.person; verb = found
            } else {
                continue
            }
            let verbToken = tokens[verb]
            guard let reading = onlyReading(of: verbToken), isOnly(reading, "cp", for: person),
                  let other = otherClause(ofClauseAt: trigger.start, verb: verb, in: tokens), other.verb != verb,
                  let otherReading = onlyReading(of: tokens[other.verb]), isOnly(otherReading, "if", for: other.person),
                  let fix = lexicon.conjugate(reading.verb, "if" + person), fix != verbToken.normalized else { continue }
            issues.append(issue(
                .futureAfterQuand, .error, from: verb, through: verb, in: tokens,
                replacement: matchingCase(of: verbToken.text, fix),
                explanation: explanations.render(.futureAfterQuand, ["trigger": trigger.name, "fix": fix]),
                source: "Future after quand rule · Lexique"
            ))
        }
        return issues
    }

    // MARK: Mood

    /// Flags the subjunctive of avoir or être after après que, which takes the indicative:
    /// "après que les experts aient publié" → "ont publié".
    func subjunctiveAfterApresQueIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) where index > 0 {
            guard ["que", "qu'"].contains(tokens[index].normalized), tokens[index].isAdjacentToNext,
                  tokens[index - 1].normalized == "après", tokens[index - 1].isAdjacentToNext else { continue }
            let person: String
            let start: Int
            if let pronoun = Self.subjectPersons[tokens[index + 1].normalized], tokens[index + 1].isAdjacentToNext {
                person = pronoun; start = index + 2
            } else if tokens[index].normalized == "que", let noun = nounSubject(at: index + 1, in: tokens) {
                person = noun.person; start = noun.end
            } else {
                continue
            }
            guard let verb = verbIndex(from: start, in: tokens), verb + 1 < tokens.count,
                  tokens[verb].isAdjacentToNext, !lexicon.participles(tokens[verb + 1].normalized).isEmpty,
                  let reading = onlyReading(of: tokens[verb]), ["avoir", "être"].contains(reading.verb),
                  reading.codes.allSatisfy({ $0.hasPrefix("sp") }), reading.codes.contains("sp" + person),
                  let fix = lexicon.conjugate(reading.verb, "ip" + person) else { continue }
            issues.append(issue(
                .subjunctive, .error, from: verb, through: verb, in: tokens,
                replacement: matchingCase(of: tokens[verb].text, fix),
                explanation: explanations.render(.wordChoice, [
                    "note": "Après que talks about something that has happened, so it takes the indicative, unlike avant que.",
                    "fix": fix
                ]),
                source: "Après que rule"
            ))
        }
        return issues
    }

    // MARK: Reflexive participles

    /// Verbs whose reflexive pronoun is an indirect object (parler à quelqu'un), so their
    /// participle never agrees: "elles se sont parlé".
    private static let indirectReflexiveVerbs: Set<String> = [
        "parler", "téléphoner", "écrire", "dire", "sourire", "plaire", "mentir", "succéder",
        "ressembler", "nuire", "demander", "répondre", "promettre"
    ]

    /// Body parts that follow a reflexive verb as its direct object: "se laver les mains".
    private static let bodyParts: Set<String> = [
        "main", "mains", "cheveux", "dents", "visage", "figure", "pied", "pieds", "jambe", "jambes",
        "bras", "yeux", "nez", "genou", "genoux", "cheville", "dos", "doigt", "doigts", "tête", "cou",
        "poignet", "épaule", "ongles"
    ]

    /// Flags agreement on a reflexive participle that doesn't agree: "elles se sont parlées"
    /// → "parlé", "elles se sont lavées les mains" → "lavé".
    func reflexiveParticipleIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices.dropLast(2) {
            guard ["se", "s'", "nous", "vous", "me", "m'", "te", "t'"].contains(tokens[index].normalized),
                  tokens[index].isAdjacentToNext, Self.etreForms.contains(tokens[index + 1].normalized),
                  tokens[index + 1].isAdjacentToNext else { continue }
            // "les lettres qu'elles se sont écrites": a direct object before the verb, through
            // que, makes the participle agree, so a relative clause is left alone.
            if (max(0, index - 3)..<index).contains(where: { ["que", "qu'"].contains(tokens[$0].normalized) }) { continue }
            let participle = tokens[index + 2]
            let readings = lexicon.participles(participle.normalized)
            guard readings.count == 1, let reading = readings.first,
                  reading.gender == .feminine || reading.number == .plural else { continue }
            let indirect = Self.indirectReflexiveVerbs.contains(reading.verb)
            let bodyObject = index + 4 < tokens.count && participle.isAdjacentToNext
                && ["le", "la", "les", "l'"].contains(tokens[index + 3].normalized) && tokens[index + 3].isAdjacentToNext
                && Self.bodyParts.contains(tokens[index + 4].normalized)
            guard indirect || bodyObject,
                  let fix = lexicon.participle(of: reading.verb, gender: .masculine, number: .singular),
                  fix != participle.normalized else { continue }
            let note = indirect
                ? "With \(reading.verb), the reflexive pronoun is an indirect object, so the participle doesn't agree."
                : "The body part after the verb is its direct object, so the participle doesn't agree."
            issues.append(issue(
                .participle, .error, from: index + 2, through: index + 2, in: tokens,
                replacement: matchingCase(of: participle.text, fix),
                explanation: explanations.render(.wordChoice, ["note": note, "fix": fix]),
                source: "Reflexive participle rule · Lexique"
            ))
        }
        return issues
    }
}

// MARK: - Gap rules from Wayne's entries (Dec 17, 2026 evening)

extension FrenchGrammar {

    /// Flags a reflexive verb in the past with no helper: "je me réveillé" → "je me suis
    /// réveillé". A reflexive verb always takes être, so the fix is certain.
    func missingReflexiveHelperIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        guard tokens.count >= 3 else { return issues }
        for index in 0..<(tokens.count - 2) {
            let subject = tokens[index], pronoun = tokens[index + 1], participle = tokens[index + 2]
            let subjectWord = subject.normalized == "j'" ? "je" : subject.normalized
            guard ["je", "tu", "il", "elle", "on", "ils", "elles"].contains(subjectWord),
                  subject.isAdjacentToNext, pronoun.isAdjacentToNext,
                  opensClause(tokens, subjectAt: index),
                  Self.reflexivePronouns[subjectWord]?.contains(pronoun.normalized) == true,
                  let forms = Self.reflexiveForms[pronoun.normalized],
                  lexicon.conjugations(participle.normalized).isEmpty,
                  lexicon.noun(participle.normalized) == nil,
                  participleVerb(participle.normalized) != nil,
                  let person = Self.subjectPersons[subjectWord],
                  let etre = lexicon.conjugate("être", "ip" + person) else { continue }
            let fix = matchingCase(of: pronoun.text, forms.whole) + " " + etre + " " + participle.text
            issues.append(issue(
                .auxiliary, .error, from: index + 1, through: index + 2, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "The past needs a helper verb, and a reflexive verb always takes être.", "fix": fix
                ]),
                source: "Auxiliary rule · Lexique"
            ))
        }
        return issues
    }

    /// Words after which a short noun subject starts its clause: "mais les choses va bien".
    private static let clauseLinks: Set<String> = ["mais", "et", "puis", "alors", "donc", "car", "ou", "que", "qu'"]

    /// Whether a clause can start at `index`: the start of the text, after punctuation, or
    /// after a linking word such as mais or que.
    private func clauseCanStart(at index: Int, in tokens: [Token]) -> Bool {
        index == 0 || tokens[index - 1].endsClause
            || (tokens[index - 1].isAdjacentToNext && Self.clauseLinks.contains(tokens[index - 1].normalized))
    }

    /// Flags eu or été straight after a noun subject: "mon fils eu un bon match" → "a eu".
    /// Other participles can follow a noun as adjectives ("le livre ouvert"), so only these two count.
    func missingHelperAfterNounIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = missingHelperAfterNounSubjectIssues(in: tokens)
        for index in tokens.indices where clauseCanStart(at: index, in: tokens) {
            guard let noun = nounSubject(at: index, in: tokens),
                  ["eu", "été"].contains(tokens[noun.end].normalized),
                  let avoir = lexicon.conjugate("avoir", "ip" + noun.person) else { continue }
            let participle = tokens[noun.end]
            let fix = avoir + " " + participle.text
            issues.append(issue(
                .auxiliary, .error, from: noun.end, through: noun.end, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "The past needs a helper verb before the participle.", "fix": fix
                ]),
                source: "Auxiliary rule · Lexique"
            ))
        }
        return issues
    }

    /// Singular nouns that can take a plural verb: "la plupart pensent", "un tas sont venus".
    private static let pluralMeaningNouns: Set<String> = ["plupart", "majorité", "minorité", "moitié", "nombre", "totalité", "tas", "foule", "partie"]

    /// Adverbs that can stand between a subject and its verb: "mon fils malheureusement perdu".
    private static let adverbsBeforeVerb: Set<String> = [
        "malheureusement", "heureusement", "bien", "déjà", "aussi", "toujours", "enfin", "finalement", "vraiment", "souvent"
    ]

    /// Flags any other past participle straight after a noun subject, with no helper:
    /// "un voisin venu chez moi" → "est venu", "ma famille visité ma mère" → "a visité".
    ///
    /// A participle after a noun is often an adjective ("le livre ouvert"), so the clause must
    /// have no other verb, and an avoir verb needs an object after it to show it's an action.
    private func missingHelperAfterNounSubjectIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices where clauseCanStart(at: index, in: tokens) {
            var subject = nounSubject(at: index, in: tokens)
            // "mes nouvelles chaussures arrivé": a short adjective before the noun.
            if index + 3 < tokens.count, let person = Self.subjectDeterminers[tokens[index].normalized],
               tokens[index].isAdjacentToNext, tokens[index + 1].isAdjacentToNext, tokens[index + 2].isAdjacentToNext,
               lexicon.adjectiveLemmas(of: tokens[index + 1].normalized).contains(where: { Self.prenominalAdjectives.contains($0) }),
               lexicon.noun(tokens[index + 2].normalized) != nil {
                subject = (person, index + 3)
            }
            guard let noun = subject, noun.end < tokens.count else { continue }
            var at = noun.end
            let adverb: Int? = Self.adverbsBeforeVerb.contains(tokens[at].normalized) && tokens[at].isAdjacentToNext ? at : nil
            if adverb != nil { at += 1 }
            guard at < tokens.count, !["eu", "été"].contains(tokens[at].normalized),
                  tokens[at].text.first?.isLowercase == true,
                  let verb = participleVerb(tokens[at].normalized), lexicon.conjugations(tokens[at].normalized).isEmpty
            else { continue }
            var end = at
            while end < tokens.count - 1, !tokens[end].endsClause { end += 1 }
            if end > at, tokens[(at + 1)...end].contains(where: {
                isOnlyFiniteVerb($0) || Self.etreToAvoir[$0.normalized] != nil || Self.avoirTenses[$0.normalized] != nil
            }) { continue }
            let usesEtre = Self.etreVerbs.contains(verb)
            if !usesEtre {
                guard at + 1 < tokens.count, tokens[at].isAdjacentToNext,
                      Self.determiners[tokens[at + 1].normalized] != nil else { continue }
            }
            let plural = noun.person == "3p"
            let gender = lexicon.noun(tokens[noun.end - 1].normalized)?.gender ?? .masculine
            guard let helper = lexicon.conjugate(usesEtre ? "être" : "avoir", "ip" + noun.person),
                  let participle = usesEtre
                    ? lexicon.participle(of: verb, gender: gender, number: plural ? .plural : .singular)
                    : lexicon.participle(of: verb, gender: .masculine, number: .singular) else { continue }
            let fix = [helper, adverb.map { tokens[$0].text }, participle].compactMap { $0 }.joined(separator: " ")
            issues.append(issue(
                .auxiliary, .error, from: adverb ?? at, through: at, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "The past needs a helper verb before the participle\(usesEtre ? ": \(verb) takes être, and agrees with the subject." : ".")",
                    "fix": fix
                ]),
                source: "Auxiliary rule · Lexique"
            ))
        }
        return issues
    }

    /// Flags a verb that doesn't agree with a short noun subject: "la journée étais" →
    /// "était", "les choses va" → "vont", "les travaux avançait" → "avançaient".
    ///
    /// Two cases only, both certain: a first- or second-person form after any noun subject,
    /// and a third-person singular form after a plural one. A singular subject with a plural
    /// verb is left alone, since "la plupart des gens pensent" is correct.
    func nounSubjectAgreementIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        for index in tokens.indices where clauseCanStart(at: index, in: tokens) {
            guard let noun = nounSubject(at: index, in: tokens) else { continue }
            // "le match bien étais": one adverb may stand before the verb.
            var start = noun.end
            if start < tokens.count - 1, Self.adverbsBeforeVerb.contains(tokens[start].normalized), tokens[start].isAdjacentToNext {
                start += 1
            }
            guard let verb = verbIndex(from: start, in: tokens) else { continue }
            let verbToken = tokens[verb]
            let readings = lexicon.conjugations(verbToken.normalized)
            // "les chaussures achetées hier": a participle after the noun describes it.
            guard readings.count == 1, let reading = readings.first,
                  lexicon.participles(verbToken.normalized).isEmpty else { continue }
            let persons = Set(reading.codes.map { String($0.suffix(2)) })
            let firstOrSecond = persons.isSubset(of: ["1s", "2s", "1p", "2p"])
            // "nos voiture est": the noun is singular, so the article is the slip, and the article rule fixes it.
            let nounWord = tokens[noun.end - 1].normalized
            let nounIsSingular = lexicon.noun(nounWord)?.number == .singular && !["s", "x", "z"].contains(where: { nounWord.hasSuffix($0) })
            let singularForPlural = noun.person == "3p" && persons == ["3s"] && !nounIsSingular
            // "l'équipe ont perdu": one noun, with no "de" after it, takes the il form, even
            // when it names a group. "La plupart des gens pensent" has de, so it's left alone.
            let pluralForSingular = noun.person == "3s" && persons == ["3p"] && noun.end == index + 2
                && !Self.pluralMeaningNouns.contains(tokens[index + 1].normalized)
                // "mon fils et ma femme sont": a second subject after et or ou makes it plural.
                && (index == 0 || !["et", "ou", "ni"].contains(tokens[index - 1].normalized))
            guard firstOrSecond || singularForPlural || pluralForSingular,
                  let tense = Self.tensePriority.first(where: { tense in reading.codes.contains { $0.hasPrefix(tense) } }),
                  let fix = lexicon.conjugate(reading.verb, tense + noun.person),
                  fix != verbToken.normalized else { continue }
            issues.append(issue(
                .conjugation, .error, from: verb, through: verb, in: tokens,
                replacement: matchingCase(of: verbToken.text, fix),
                explanation: explanations.render(.wordChoice, [
                    "note": pluralForSingular
                        ? "The subject is one thing, even if it's a group, so the verb takes the il or elle form."
                        : noun.person == "3p"
                        ? "The subject is plural, so the verb takes the ils form."
                        : "The subject is a noun, so the verb takes the il or elle form.",
                    "fix": fix
                ]),
                source: "Conjugation rule · Lexique"
            ))
        }
        return issues
    }

    /// Verbs that take à before an infinitive.
    private static let verbsTakingA: Set<String> = ["continuer", "commencer", "apprendre", "réussir", "hésiter"]

    /// Flags a verb straight after continuer or commencer, which need à and an infinitive:
    /// "je veux continuer écrirait" → "continuer à écrire".
    func infinitiveAfterContinuerIssues(in tokens: [Token]) -> [Issue] {
        var issues: [Issue] = []
        guard tokens.count >= 2 else { return issues }
        for index in 0..<(tokens.count - 1) where tokens[index].isAdjacentToNext {
            guard Self.verbsTakingA.contains(where: { isForm(tokens[index].normalized, of: $0) }) else { continue }
            let next = tokens[index + 1]
            let word = next.normalized
            guard lexicon.noun(word) == nil, lexicon.adjectiveLemmas(of: word).isEmpty,
                  !Self.preverbalWords.contains(word) else { continue }
            let infinitive: String
            if lexicon.isInfinitive(word) {
                infinitive = word
            } else if let reading = onlyReading(of: next), lexicon.participles(word).isEmpty {
                infinitive = reading.verb
            } else {
                continue
            }
            let fix = "à " + infinitive
            issues.append(issue(
                .wordChoice, .error, from: index + 1, through: index + 1, in: tokens,
                replacement: fix,
                explanation: explanations.render(.wordChoice, [
                    "note": "Continuer and commencer take à before an infinitive.", "fix": fix
                ]),
                source: "Word-choice rule"
            ))
        }
        return issues
    }
}
