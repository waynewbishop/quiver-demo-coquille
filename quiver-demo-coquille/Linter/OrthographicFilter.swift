// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import Foundation

/// The orthographic layer: system spelling, Lexique validation and Quiver suggestion ranking.
struct OrthographicFilter: LinguisticFilter {
    let identifier = "orthography.spelling"
    let layer = LinguisticLayer.orthography
    let targetLevel = CefrLevel.a1

    let spellChecker: any SpellChecker
    let lexicon: Lexicon
    let explanations: ExplanationTemplates

    /// Turns misspellings into issues, skipping any word the lexicon knows.
    ///
    /// Only guesses the lexicon knows are offered: the Mac's French spellchecker also
    /// returns English words, so "fro" would otherwise become "from". A misspelling
    /// with no French guess is still underlined, as a warning with no fix: seeing the
    /// mistake comes first, and a name the system doesn't know never blocks play.
    ///
    /// The system checks an elided word whole, so "l'apres-midi" comes back with the
    /// guess "l'après-midi". The lexicon has neither the article nor every compound, so
    /// words are looked up as `knows(_:)` and `isFrenchGuess(_:)` describe.
    ///
    /// Two words typed as one, such as "mecouche", are split before the system's guesses
    /// are ranked: two exact lexicon words are stronger evidence than a guess a letter or
    /// two away, and the system never suggests a space.
    func evaluate(_ context: LintContext) -> [Issue] {
        let misspellings = spellChecker.misspellings(in: context.text)
        var issues = misspellings.compactMap { issue(for: $0, in: context) }

        // The system spellchecker passes over some accent slips, such as a lone "á", so
        // every word Lexique doesn't know is also checked against the accented spellings it
        // does know. A word the system already reported is left to the issue above.
        let reported = misspellings.map { $0.offset..<($0.offset + $0.word.count) }
        for token in context.tokens where !reported.contains(where: { $0.overlaps(token.offset..<token.end) }) {
            // An elided article, as in l', is checked with the word after it.
            guard !token.normalized.hasSuffix("'") else { continue }
            // A capital in mid-sentence marks a name, as in "Rene", which isn't a slip for René.
            if token.text.first?.isUppercase == true && !Self.opensSentence(at: token.offset, in: context.text)
                && !Self.capitalizedHolidays.contains(token.normalized) {
                continue
            }
            if let issue = accentIssue(typed: token.text, at: token.offset, in: context, reportedBySystem: false) {
                issues.append(issue)
            }
        }
        return issues
    }

    /// The issue for one word the system spellchecker reports, or nil when Lexique knows it.
    private func issue(for misspelling: Misspelling, in context: LintContext) -> Issue? {
        guard !knows(misspelling.word) else { return nil }
        // A capital anywhere but a sentence's first word marks a name, as in "Trader Joe's"
        // or "Woodinville", which no dictionary can be expected to know. Holidays such as
        // "Noel" still get their accents.
        if Self.isName(misspelling.word, at: misspelling.offset, in: context.text) { return nil }
        if mayBeRunTogether(misspelling, in: context.text), let fix = runTogetherFix(for: misspelling.word) {
            return runTogetherIssue(misspelling, fix: fix)
        }
        let frenchGuesses = misspelling.guesses.filter(isFrenchGuess)
        // A lone á or â is a or à, whatever else the system guesses, so the accent check
        // decides it and its context rules, such as a warning where both fit, always apply.
        if Set(lexicon.accentedSpellings(of: Self.withoutElision(misspelling.word))) == ["a", "à"],
           let accent = accentIssue(typed: misspelling.word, at: misspelling.offset, in: context, reportedBySystem: true),
           accent.replacement != nil {
            return accent
        }
        // Quiver ranks the French guesses by letter-pair similarity to the typo.
        guard let best = SuggestionRanker.ranked(frenchGuesses, for: misspelling.word).first else {
            // With no French guess from the system, Lexique may still know the word with
            // other accents, as in "pére" for père.
            return accentIssue(typed: misspelling.word, at: misspelling.offset, in: context, reportedBySystem: true)
                ?? unknownWordIssue(misspelling)
        }
        let changed = Self.changedPart(of: misspelling.word, toReach: best)
        // An accent-only fix gets the accent check's wording, which says which accent is
        // wrong, and picks à or a by the words around it.
        if changed == Self.accentsPart,
           let accent = accentIssue(typed: misspelling.word, at: misspelling.offset, in: context, reportedBySystem: true, fallback: best),
           accent.replacement != nil {
            return accent
        }
        let explanation = explanations.render(.spelling, [
            "word": misspelling.word,
            "suggestion": best,
            "where": changed
        ])
        return Issue(
            // A fix that only changes accents counts as an accent slip in the learner's
            // weak spots, not a spelling one, even where Lexique lacks the word, as après-midi.
            kind: changed == Self.accentsPart ? .accent : .spelling,
            severity: .error,
            offset: misspelling.offset,
            length: misspelling.word.count,
            original: misspelling.word,
            replacement: best,
            reason: explanation.reason,
            hint: explanation.hint,
            source: "System spellcheck · ranked by Quiver"
        )
    }

    // MARK: - Accents

    /// What `changedPart(of:toReach:)` says when only the accents differ.
    static let accentsPart = "the accents"

    /// The accented letters French writes. Any other mark, such as the acute on á or ó,
    /// is never French.
    static let frenchMarkedLetters = Set("àâäéèêëîïôöùûüÿç")

    /// An accent issue for `typed` when Lexique doesn't know it but knows the same letters
    /// with other accents, cedillas or diaereses, as in "trés", "ecole", "garcon" or "á".
    ///
    /// Missing, extra and wrong accents are all caught, and a mark French never uses is
    /// named. Where Lexique knows several spellings and none stands out, as tête, tète
    /// and tété for "tete", the word is flagged without a fix only when the system
    /// spellchecker reported it or its accent is never French; otherwise it's left alone.
    ///
    /// `fallback`, the system's best guess, settles a tie, as tête for "tete".
    private func accentIssue(
        typed: String, at offset: Int, in context: LintContext, reportedBySystem: Bool, fallback: String? = nil
    ) -> Issue? {
        guard !knows(typed) else { return nil }
        // "L'ecole": the elided article stays as typed, and the word behind it is checked.
        let word = Self.withoutElision(typed)
        guard !word.isEmpty, word.count <= typed.count,
              word.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "'" }) else { return nil }
        let prefix = String(typed.prefix(typed.count - word.count))
        let typedWord = String(typed.suffix(word.count))

        let spellings = lexicon.accentedSpellings(of: word)
        guard !spellings.isEmpty else { return nil }
        let foreignMark = word.first { Self.isMarked($0) && !Self.frenchMarkedLetters.contains($0) }
        let tieBreak = fallback.map(Self.withoutElision).flatMap { guess in spellings.contains(guess) ? guess : nil }
        let previous = previousWord(before: offset, in: context)
        let pick = Self.likeliestSpelling(of: word, among: spellings, after: previous,
                                          beforeName: nameFollows(offset + typed.count, in: context)) ?? tieBreak

        guard let pick else {
            guard reportedBySystem || foreignMark != nil else { return nil }
            let explanation = explanations.render(.accentCheck, ["word": typed])
            return accentIssue(typed, at: offset, fix: nil, severity: .error, explanation: explanation)
        }

        let fix = prefix + Self.matchingCase(pick, of: typedWord)
        let explanation: Explanation
        if let foreignMark {
            explanation = explanations.render(.accentNeverUsed, ["word": typed, "letter": String(foreignMark), "suggestion": fix])
        } else {
            explanation = explanations.render(Self.accentMistake(from: word, to: pick), ["word": typed, "suggestion": fix])
        }
        // A word the system spellchecker let through is a warning, unless its accent is never French.
        // Where a or à could both be meant, the fix is a warning, so a guess never blocks.
        let ambiguous = Set(spellings) == ["a", "à"] && Self.ambiguousBeforeA.contains(previous ?? "")
        let severity: Severity = (reportedBySystem || foreignMark != nil) && !ambiguous ? .error : .warning
        return accentIssue(typed, at: offset, fix: fix, severity: severity, explanation: explanation)
    }

    /// An accent issue over `typed` at `offset`.
    private func accentIssue(_ typed: String, at offset: Int, fix: String?, severity: Severity, explanation: Explanation) -> Issue {
        Issue(
            kind: .accent,
            severity: severity,
            offset: offset,
            length: typed.count,
            original: typed,
            replacement: fix,
            reason: explanation.reason,
            hint: explanation.hint,
            source: "Lexique · accents"
        )
    }

    /// The normalized word just before character `offset` in the same clause, or nil at the
    /// start of the text or after punctuation, as in "Qui, á ton avis…", where qui isn't
    /// the subject of a verb a.
    private func previousWord(before offset: Int, in context: LintContext) -> String? {
        guard let previous = context.tokens.last(where: { $0.end <= offset }) else { return nil }
        let characters = Array(context.text)
        guard previous.end <= offset, offset <= characters.count else { return nil }
        let between = characters[previous.end..<offset]
        return between.contains(where: { Self.clauseBreaks.contains($0) || $0.isNewline }) ? nil : previous.normalized
    }

    /// Whether the next word in the same clause after character `offset` starts with a
    /// capital, as Paris in "Fais ça á Paris": a place or a name, which takes à.
    private func nameFollows(_ offset: Int, in context: LintContext) -> Bool {
        guard let next = context.tokens.first(where: { $0.offset >= offset }) else { return false }
        let characters = Array(context.text)
        guard offset <= next.offset, next.offset <= characters.count else { return false }
        let between = characters[offset..<next.offset]
        guard !between.contains(where: { Self.clauseBreaks.contains($0) || $0.isNewline }) else { return false }
        return next.text.first?.isUppercase == true
    }

    /// Punctuation that ends a clause or sets a phrase apart, so the word before it says
    /// nothing about the word after.
    static let clauseBreaks: Set<Character> = [",", ";", ":", ".", "!", "?", "(", ")", "«", "»", "\"", "—", "–"]

    /// Words after which a lone á could be the verb a or the preposition à, as in
    /// "c'est lui qui a gagné" and "ça à Paris": the fix is offered as a warning.
    static let ambiguousBeforeA: Set<String> = ["qui", "ça", "cela"]

    /// Whether `character` carries an accent, a cedilla or a diaeresis.
    static func isMarked(_ character: Character) -> Bool {
        let letter = String(character)
        return Lexicon.withoutMarks(letter) != letter
    }

    /// Everyday words whose bare letters also spell a rare word, so a missing accent is
    /// almost surely one of these: après (not âpres), déjà, où, là, été, même. Not tête:
    /// "tete" could as well be tète or tété, so the system's guess settles it, or nothing does.
    static let everydaySpellings: Set<String> = [
        "après", "très", "déjà", "où", "là", "été", "même", "côté", "fête", "être", "mère",
        "père", "frère", "école", "café", "thé", "bientôt", "tôt", "forêt", "noël", "pâques", "voilà", "deçà"
    ]

    /// Holidays written with a capital in mid-sentence that still need their accents: "de Noel" → "de Noël".
    static let capitalizedHolidays: Set<String> = ["noel", "paques"]

    /// Whether `word` at `offset` reads as a name: capitalized, not the first word of its
    /// sentence, and not a holiday that still needs its accents.
    static func isName(_ word: String, at offset: Int, in text: String) -> Bool {
        guard word.first?.isUppercase == true, !opensSentence(at: offset, in: text) else { return false }
        return !capitalizedHolidays.contains(withoutAccents(word))
    }

    /// The spelling among `spellings` the learner most likely meant by `word`, or nil
    /// when none stands out.
    ///
    /// A lone á or â is à, except where only the verb avoir fits, as in "il á faim".
    /// Otherwise the spelling that keeps a mark wherever the learner put one, and none
    /// where they didn't, wins: "éléve" is élève rather than élevé. An everyday spelling
    /// settles a tie first.
    static func likeliestSpelling(of word: String, among spellings: [String], after previous: String?,
                                  beforeName: Bool = false) -> String? {
        if spellings.count == 1 {
            return spellings[0]
        }
        if Set(spellings) == ["a", "à"] {
            // After qui, ça or cela, a name or place next means à: "Fais ça á Paris".
            if beforeName && ambiguousBeforeA.contains(previous ?? "") {
                return "à"
            }
            return ["il", "elle", "on", "ça", "cela", "qui", "y"].contains(previous ?? "") ? "a" : "à"
        }
        // "apres" is après far more often than âpres: an everyday word settles the tie.
        let everyday = spellings.filter { everydaySpellings.contains($0) }
        if everyday.count == 1 {
            return everyday[0]
        }
        let letters = Array(word)
        let scored = spellings.map { spelling in
            (spelling, zip(letters, Array(spelling)).filter { isMarked($0) == isMarked($1) }.count)
        }
        guard let best = scored.map({ $0.1 }).max() else { return nil }
        let top = scored.filter { $0.1 == best }
        return top.count == 1 ? top[0].0 : nil
    }

    /// Which accent slip turns `word` into `fix`: a mark missing, one too many, or a wrong
    /// one, which includes a mark on the wrong letter.
    static func accentMistake(from word: String, to fix: String) -> ExplanationKey {
        var missing = false
        var extra = false
        var wrong = false
        for (typed, correct) in zip(Array(word.lowercased()), Array(fix.lowercased())) where typed != correct {
            switch (isMarked(typed), isMarked(correct)) {
            case (false, true): missing = true
            case (true, false): extra = true
            default: wrong = true
            }
        }
        if wrong || (missing && extra) {
            return .accentWrong
        }
        return missing ? .accentMissing : .accentExtra
    }

    /// Where `word` must change to become `suggestion`, as the hint names it: "the accents",
    /// "the ending", "the start" or "the middle".
    ///
    /// The hint points the learner at the part to rework without giving the answer,
    /// which stays behind Show fix.
    static func changedPart(of word: String, toReach suggestion: String) -> String {
        let typo = Array(word.lowercased())
        let fix = Array(suggestion.lowercased())
        let unaccented: (String) -> String = { $0.folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr")).lowercased() }
        if typo != fix && unaccented(word) == unaccented(suggestion) {
            return accentsPart
        }

        var sharedStart = 0
        while sharedStart < min(typo.count, fix.count) && typo[sharedStart] == fix[sharedStart] {
            sharedStart += 1
        }
        var sharedEnd = 0
        while sharedEnd < min(typo.count, fix.count) - sharedStart
                && typo[typo.count - 1 - sharedEnd] == fix[fix.count - 1 - sharedEnd] {
            sharedEnd += 1
        }

        // The letters of the typo that differ run from `sharedStart` up to `changeEnd`.
        let changeEnd = typo.count - sharedEnd
        if sharedStart >= typo.count * 2 / 3 {
            return "the ending"
        } else if changeEnd <= (typo.count + 2) / 3 {
            return "the start"
        } else {
            return "the middle"
        }
    }

    /// The articles and pronouns French elides before a vowel, as in l'école and jusqu'ici.
    static let elisions: Set<String> = [
        "l", "d", "j", "m", "t", "s", "n", "c", "qu", "jusqu", "lorsqu", "puisqu", "quoiqu"
    ]

    /// `word`, lowercased, with any elided article or pronoun in front set aside: "L'école" becomes "école".
    static func withoutElision(_ word: String) -> String {
        let normalized = FrenchTokenizer.normalize(word)
        guard let apostrophe = normalized.firstIndex(of: "'") else { return normalized }
        let rest = normalized[normalized.index(after: apostrophe)...]
        guard elisions.contains(String(normalized[..<apostrophe])), !rest.isEmpty else { return normalized }
        return String(rest)
    }

    /// Whether the lexicon knows `word` as written or once its elision is set aside.
    private func knows(_ word: String) -> Bool {
        let bare = Self.withoutElision(word)
        return lexicon.contains(FrenchTokenizer.normalize(word)) || lexicon.contains(bare)
            || Self.everydayWordsLexiqueLacks.contains(bare)
    }

    /// Everyday words Lexique leaves out, which the iOS spellchecker can also miss and
    /// "fix": appli is not a slip for appui (Codex audit, Dec 19, 2026).
    static let everydayWordsLexiqueLacks: Set<String> = [
        "appli", "applis", "wifi", "smartphone", "smartphones", "email", "emails", "podcast", "podcasts"
    ]

    /// Whether a system guess is French: a word the lexicon knows, or a compound whose
    /// every part it knows, as in après-midi, which Lexique leaves out.
    ///
    /// Compounds are accepted part by part only as guesses, which the system already
    /// knows as words; a typed compound is still checked whole.
    private func isFrenchGuess(_ guess: String) -> Bool {
        if knows(guess) { return true }
        let parts = Self.withoutElision(guess).split(separator: "-")
        guard parts.count > 1 else { return false }
        return parts.allSatisfy { lexicon.contains(String($0)) }
    }

    // MARK: - Run-together words

    /// The function words a learner most often runs into the next word, as in "mecouche" or "dela".
    static let runOnHeads: Set<String> = [
        "je", "me", "te", "se", "le", "la", "les", "ne", "de", "du", "des", "ce",
        "un", "une", "il", "elle", "on", "nous", "vous", "ils", "elles", "en", "y",
        "tu", "mon", "ma", "mes", "ton", "ta", "tes", "son", "sa", "ses",
        "au", "aux", "et", "qui", "que", "très", "si"
    ]

    /// The letters that open a word with a vowel sound, before which French elides.
    private static let vowelSounds = Set("aeiouyhàâäéèêëîïôöùûü")

    /// Short words that often sit in the middle or at the end of a run of three, as in
    /// "nemangepas" or "cestbon", beyond the function words that can open one.
    private static let runOnLinks: Set<String> = [
        "est", "es", "suis", "sont", "ai", "as", "pas", "plus", "jamais", "rien", "point"
    ]

    /// The one way `word` splits into a function word and a known word, such as
    /// "mecouche" → "me couche" or "jaime" → "j'aime", or nil when there's no such split
    /// or more than one.
    ///
    /// The second word must be at least three letters or a function word itself, because
    /// Lexique lists fragments such as "ya" and "rai" that would otherwise qualify.
    ///
    /// Only when no two-word split exists are three words tried, as in "nemangepas" →
    /// "ne mange pas", "jemappelle" → "je m'appelle" and "cestbon" → "c'est bon".
    func runTogetherFix(for word: String) -> String? {
        let letters = Array(FrenchTokenizer.normalize(word))
        guard letters.count >= 4, !letters.contains("'") else { return nil }
        var fixes = twoWordFixes(letters)
        if fixes.isEmpty && letters.count >= 6 {
            fixes = threeWordFixes(letters)
        }
        guard fixes.count == 1, let fix = fixes.first else { return nil }
        return Self.matchingCase(fix, of: word)
    }

    /// Every way `letters` splits into a function word and a known word, with the space or
    /// apostrophe that joins them.
    private func twoWordFixes(_ letters: [Character]) -> Set<String> {
        var fixes: Set<String> = []
        for cut in 1..<(letters.count - 1) {
            let head = String(letters[..<cut])
            let tail = String(letters[cut...])
            guard tail.count >= 3 || Self.runOnHeads.contains(tail), lexicon.contains(tail) else { continue }
            if Self.runOnHeads.contains(head) {
                fixes.insert(head + " " + tail)
            }
            if Self.elisions.contains(head), let first = tail.first, Self.vowelSounds.contains(first) {
                fixes.insert(head + "'" + tail)
            }
        }
        return fixes
    }

    /// Every way `letters` splits into three words: a function word, then two more where
    /// at least one is a function word, an elided word or a common link such as "pas".
    ///
    /// Requiring that anchor keeps two arbitrary lexicon words from qualifying.
    private func threeWordFixes(_ letters: [Character]) -> Set<String> {
        var fixes: Set<String> = []
        for firstCut in 1..<(letters.count - 3) {
            let head = String(letters[..<firstCut])
            let rest = Array(letters[firstCut...])
            guard let first = rest.first else { continue }
            var joiners: [String] = []
            if Self.runOnHeads.contains(head) { joiners.append(" ") }
            if Self.elisions.contains(head), Self.vowelSounds.contains(first) { joiners.append("'") }
            guard !joiners.isEmpty else { continue }

            for secondCut in 1..<(rest.count - 1) {
                let middle = String(rest[..<secondCut])
                let tail = String(rest[secondCut...])
                guard isRunOnWord(tail), tail.count >= 3 || Self.runOnHeads.contains(tail) || Self.runOnLinks.contains(tail) else { continue }
                var middleForms: [String] = []
                if isRunOnWord(middle) { middleForms.append(middle + " ") }
                if Self.elisions.contains(middle), let tailFirst = tail.first, Self.vowelSounds.contains(tailFirst) {
                    middleForms.append(middle + "'")
                }
                let anchored = Self.runOnHeads.contains(middle) || Self.runOnLinks.contains(middle)
                    || Self.runOnHeads.contains(tail) || Self.runOnLinks.contains(tail)
                    || middleForms.contains { $0.hasSuffix("'") }
                guard anchored else { continue }
                for joiner in joiners {
                    for form in middleForms {
                        fixes.insert(head + joiner + form + tail)
                    }
                }
            }
        }
        return fixes
    }

    /// Whether `word` can stand as one of three: three letters or more, or a function word or link, and known.
    private func isRunOnWord(_ word: String) -> Bool {
        (word.count >= 3 || Self.runOnHeads.contains(word) || Self.runOnLinks.contains(word)) && lexicon.contains(word)
    }

    /// `fix` with a capital first letter when `word` starts with one: "Jesuis" becomes "Je suis".
    static func matchingCase(_ fix: String, of word: String) -> String {
        guard let first = word.first, first.isUppercase else { return fix }
        return fix.prefix(1).uppercased() + fix.dropFirst()
    }

    /// Whether a misspelling may be two words run together rather than another kind of slip.
    ///
    /// A capital in mid-sentence marks a name the system doesn't know, as in "Lemarchand",
    /// so it's never split. When the system offers the same letters with accents, the word
    /// may be a missing accent ("demanger" for "démanger" rather than "de manger"), so the
    /// split steps aside and the usual ranking decides.
    private func mayBeRunTogether(_ misspelling: Misspelling, in text: String) -> Bool {
        let word = misspelling.word
        if word.first?.isUppercase == true && !Self.opensSentence(at: misspelling.offset, in: text) {
            return false
        }
        let folded = Self.withoutAccents(word)
        return !misspelling.guesses.contains { guess in
            guess.lowercased() != word.lowercased() && Self.withoutAccents(guess) == folded
        }
    }

    /// Whether the word at character `offset` is the first of its sentence.
    private static func opensSentence(at offset: Int, in text: String) -> Bool {
        let before = text.prefix(offset).trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "«\"“")))
        guard let last = before.last else { return true }
        return ".!?…".contains(last)
    }

    /// `word`, lowercased, with its accents removed.
    private static func withoutAccents(_ word: String) -> String {
        word.folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr")).lowercased()
    }

    /// A run-together word: a warning whose fix puts back the space or apostrophe.
    ///
    /// It's a warning, not an error, so it never locks playback while the check is new.
    private func runTogetherIssue(_ misspelling: Misspelling, fix: String) -> Issue {
        let explanation = explanations.render(.runTogether, ["word": misspelling.word, "fix": fix])
        return Issue(
            kind: .spelling,
            severity: .warning,
            offset: misspelling.offset,
            length: misspelling.word.count,
            original: misspelling.word,
            replacement: fix,
            reason: explanation.reason,
            hint: explanation.hint,
            source: "System spellcheck · split by Lexique"
        )
    }

    /// A misspelling with no French guess: the word is flagged and the learner finds the fix.
    private func unknownWordIssue(_ misspelling: Misspelling) -> Issue {
        let explanation = explanations.render(.unknownWord, ["word": misspelling.word])
        return Issue(
            kind: .spelling,
            severity: .warning,
            offset: misspelling.offset,
            length: misspelling.word.count,
            original: misspelling.word,
            replacement: nil,
            reason: explanation.reason,
            hint: explanation.hint,
            source: "System spellcheck"
        )
    }
}
