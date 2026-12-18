// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

// Builds the French lexicon slice the app bundles, from the full Lexique 3.83 table.
//
// Usage:
//   swift Tools/BuildLexicon.swift /path/to/Lexique383.tsv quiver-demo-coquille/LanguagePacks/French/fr.lexicon.json [Tools/fr.noun-gender-overrides.json]
//
// The optional third file sets the gender of common nouns Lexique leaves blank,
// such as maison; it defaults to Tools/fr.noun-gender-overrides.json when present.
// Tools/fr.adjective-overrides.json, when present, completes adjectives Lexique
// splits or leaves incomplete, such as nouveau and nouvelle. Apple's French spellchecker
// adds the œ spelling of every word Lexique writes with oe, such as sœur beside soeur,
// so the script runs on a Mac.
//
// The raw table (about 142,000 rows, 26 MB) never ships in the app. The slice keeps
// only what the linter's rules read: each noun's gender and number, each adjective's
// four forms, every verb form, each past participle's verb, gender and number, each
// conjugated form's verb, tense and person, and every other known spelling. The output is derived
// from Lexique and so carries Lexique's CC BY-SA 4.0 license.

import AppKit
import Foundation

// MARK: - Output shape

/// The bundled lexicon file, mirrored by `Lexicon` in the app.
struct LexiconFile: Codable {
    let source: String
    let license: String
    let generatedBy: String
    /// Noun spelling → gender (`m`, `f`, or `x` for both) followed by number (`s`, `p`, or `x`).
    let nouns: [String: String]
    /// Adjective lemma → its forms in the order masculine singular, feminine singular,
    /// masculine plural, feminine plural. An empty string means Lexique lists no such form.
    let adjectives: [String: [String]]
    /// Every spelling Lexique tags as a verb or auxiliary.
    let verbs: [String]
    /// Past participle → each verb it belongs to and its gender and number code, as for
    /// nouns: "mangée" → [["manger", "fs"]].
    let participles: [String: [[String]]]
    /// Conjugated verb form → each verb it belongs to and the tense-and-person codes it
    /// serves: "va" → [["aller", "ip3s"]]. A code is a tense (ip present, ii imperfect,
    /// if future, is simple past, cp conditional, sp subjunctive, si imperfect
    /// subjunctive) then a person and number, as in "ip1s".
    let conjugations: [String: [[String]]]
    /// Every remaining spelling: adverbs, prepositions, pronouns, determiners and so on.
    let otherWords: [String]
}

// MARK: - Reading Lexique

let arguments = CommandLine.arguments
guard arguments.count == 3 || arguments.count == 4 else {
    FileHandle.standardError.write(Data("usage: swift BuildLexicon.swift <Lexique383.tsv> <output.json> [overrides.json]\n".utf8))
    exit(1)
}

let table = try String(contentsOf: URL(fileURLWithPath: arguments[1]), encoding: .utf8)
// Lexique uses CRLF line endings, which Swift reads as one "\r\n" Character,
// so split on any newline rather than on "\n" alone.
var lines = table.split(whereSeparator: \.isNewline)
let header = lines.removeFirst().split(separator: "\t", omittingEmptySubsequences: false).map(String.init)

/// Returns the position of a named Lexique column, stopping if the table layout changed.
func column(_ name: String) -> Int {
    guard let index = header.firstIndex(of: name) else {
        FileHandle.standardError.write(Data("missing column \(name)\n".utf8))
        exit(1)
    }
    return index
}

let orthoColumn = column("ortho")
let lemmaColumn = column("lemme")
let categoryColumn = column("cgram")
let genderColumn = column("genre")
let numberColumn = column("nombre")
let verbInfoColumn = column("infover")

var nounGenders: [String: Set<Character>] = [:]
var nounNumbers: [String: Set<Character>] = [:]
// Lemma → slot ("ms", "fs", "mp", "fp") → form. Specific rows win over blank-field rows.
var adjectiveSlots: [String: [String: String]] = [:]
var adjectiveSlotIsSpecific: [String: [String: Bool]] = [:]
var verbs: Set<String> = []
/// Lexique's finite tenses and the two letters each one is stored as.
let tenseCodes = ["ind:pre": "ip", "ind:imp": "ii", "ind:fut": "if", "ind:pas": "is", "cnd:pre": "cp", "sub:pre": "sp", "sub:imp": "si"]
// "form|lemma" → the tense-and-person codes its rows serve.
var conjugationCodes: [String: Set<String>] = [:]
// "form|lemma" → the genders and numbers its participle rows serve.
var participleGenders: [String: Set<Character>] = [:]
var participleNumbers: [String: Set<Character>] = [:]
var others: Set<String> = []

for line in lines {
    let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
    guard fields.count == header.count else { continue }
    let form = fields[orthoColumn]
    // Multiword entries ("a capella") are never a single token in the editor.
    guard !form.isEmpty, !form.contains(" ") else { continue }

    let gender = fields[genderColumn]
    let number = fields[numberColumn]
    // A blank gender or number in Lexique means the form serves both.
    let genders: [Character] = gender.isEmpty ? ["m", "f"] : Array(gender.prefix(1))
    let numbers: [Character] = number.isEmpty ? ["s", "p"] : Array(number.prefix(1))

    switch fields[categoryColumn] {
    case "NOM":
        nounGenders[form, default: []].formUnion(genders)
        nounNumbers[form, default: []].formUnion(numbers)
    case "ADJ":
        let lemma = fields[lemmaColumn]
        let isSpecific = !gender.isEmpty && !number.isEmpty
        for g in genders {
            for n in numbers {
                let slot = "\(g)\(n)"
                let existingIsSpecific = adjectiveSlotIsSpecific[lemma]?[slot] ?? false
                if adjectiveSlots[lemma]?[slot] == nil || (isSpecific && !existingIsSpecific) {
                    adjectiveSlots[lemma, default: [:]][slot] = form
                    adjectiveSlotIsSpecific[lemma, default: [:]][slot] = isSpecific
                }
            }
        }
    case "VER", "AUX":
        verbs.insert(form)
        // Past participles keep their verb, gender and number for the auxiliary rules.
        for entry in fields[verbInfoColumn].split(separator: ";") {
            let parts = entry.split(separator: ":").map(String.init)
            if parts.count == 3, let tense = tenseCodes[parts[0] + ":" + parts[1]] {
                conjugationCodes[form + "|" + fields[lemmaColumn], default: []].insert(tense + parts[2])
            }
        }
        if fields[verbInfoColumn].contains("par:pas") {
            let key = form + "|" + fields[lemmaColumn]
            participleGenders[key, default: []].formUnion(genders)
            participleNumbers[key, default: []].formUnion(numbers)
        }
    default:
        others.insert(form)
    }
}

// MARK: - Gender overrides

/// The hand-checked genders in `fr.noun-gender-overrides.json`.
struct GenderOverrides: Codable {
    let note: String
    /// Singular noun → "m" or "f", or "x" for a noun Lexique gives one gender that
    /// really takes either, such as le chèvre (the cheese) and la chèvre (the goat).
    let nouns: [String: String]
}

let overridesPath = arguments.count == 4 ? arguments[3] : "Tools/fr.noun-gender-overrides.json"
var overridden = 0
if let overridesData = FileManager.default.contents(atPath: overridesPath) {
    let overrides = try JSONDecoder().decode(GenderOverrides.self, from: overridesData)
    for (noun, gender) in overrides.nouns {
        guard let letter = gender.first, gender.count == 1, "mfx".contains(letter), nounGenders[noun] != nil else {
            FileHandle.standardError.write(Data("bad override \(noun): \(gender)\n".utf8))
            exit(1)
        }
        let genders: Set<Character> = letter == "x" ? ["m", "f"] : [letter]
        nounGenders[noun] = genders
        overridden += 1
        // The regular plural shares the gender, as in maisons; souris and pas are their own plural.
        let plural = noun + "s"
        if !noun.hasSuffix("s"), nounGenders[plural] != nil {
            nounGenders[plural] = genders
        }
    }
} else if arguments.count == 4 {
    FileHandle.standardError.write(Data("missing overrides file \(overridesPath)\n".utf8))
    exit(1)
}

// MARK: - Writing the slice

/// Collapses a set of gender or number codes into one letter, `x` when both apply.
func code(_ values: Set<Character>) -> String {
    values.count == 1 ? String(values.first ?? "x") : "x"
}

var nouns: [String: String] = [:]
for (form, genders) in nounGenders {
    nouns[form] = code(genders) + code(nounNumbers[form] ?? [])
}

var adjectives: [String: [String]] = [:]
for (lemma, slots) in adjectiveSlots {
    adjectives[lemma] = ["ms", "fs", "mp", "fp"].map { slots[$0] ?? "" }
}

// MARK: - Adjective overrides

/// The hand-checked adjectives in `fr.adjective-overrides.json`.
struct AdjectiveOverrides: Codable {
    let note: String
    /// Lemma → its four forms, replacing whatever Lexique lists.
    let forms: [String: [String]]
    /// Partial or stray lemmas whose forms all belong to another adjective.
    let remove: [String]
}

var adjectiveOverrides = 0
if let overridesData = FileManager.default.contents(atPath: "Tools/fr.adjective-overrides.json") {
    let overrides = try JSONDecoder().decode(AdjectiveOverrides.self, from: overridesData)
    for (lemma, forms) in overrides.forms {
        guard adjectives[lemma] != nil, forms.count == 4, !forms.contains("") else {
            FileHandle.standardError.write(Data("bad adjective override \(lemma): \(forms)\n".utf8))
            exit(1)
        }
        adjectives[lemma] = forms
        adjectiveOverrides += 1
    }
    for lemma in overrides.remove {
        guard let forms = adjectives.removeValue(forKey: lemma) else {
            FileHandle.standardError.write(Data("unknown adjective to remove: \(lemma)\n".utf8))
            exit(1)
        }
        // Removing a lemma must never drop a spelling the app knows.
        let remaining = Set(adjectives.values.flatMap { $0 })
        for form in forms where !form.isEmpty && !remaining.contains(form) {
            FileHandle.standardError.write(Data("removing \(lemma) would drop \(form)\n".utf8))
            exit(1)
        }
        adjectiveOverrides += 1
    }
}

var participles: [String: [[String]]] = [:]
for (key, genders) in participleGenders {
    let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { continue }
    participles[parts[0], default: []].append([parts[1], code(genders) + code(participleNumbers[key] ?? [])])
}
for form in participles.keys {
    participles[form]?.sort { $0[0] < $1[0] }
}

var conjugations: [String: [[String]]] = [:]
for (key, codes) in conjugationCodes {
    let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { continue }
    conjugations[parts[0], default: []].append([parts[1], codes.sorted().joined(separator: " ")])
}
for form in conjugations.keys {
    conjugations[form]?.sort { $0[0] < $1[0] }
}

// MARK: - Verb overrides

// Tools/fr.verb-overrides.json, when present, adds verbs Lexique 3.83 lacks, each
// conjugated like a verb it has with a prefix added, as télétravailler from travailler.
// Every form, participle and conjugation code of the model verb is copied with the prefix.

/// The hand-checked verbs in `fr.verb-overrides.json`.
struct VerbOverrides: Codable {
    struct Derived: Codable {
        /// The verb Lexique has, conjugated the same way, as "travailler".
        let model: String
        /// What goes before each of its forms, as "télé".
        let prefix: String
    }
    /// New verb → how to derive it, as "télétravailler" → travailler with "télé".
    let derived: [String: Derived]
}

var verbOverrides = 0
if let overridesData = FileManager.default.contents(atPath: "Tools/fr.verb-overrides.json") {
    let overrides = try JSONDecoder().decode(VerbOverrides.self, from: overridesData)
    for (verb, rule) in overrides.derived.sorted(by: { $0.key < $1.key }) {
        let modelStem = String(rule.model.dropLast(2))
        var copied = 0
        for (form, entries) in conjugations {
            for entry in entries where entry[0] == rule.model {
                conjugations[rule.prefix + form, default: []].append([verb, entry[1]])
                verbs.insert(rule.prefix + form)
                copied += 1
            }
        }
        for (form, entries) in participles {
            for entry in entries where entry[0] == rule.model {
                participles[rule.prefix + form, default: []].append([verb, entry[1]])
                verbs.insert(rule.prefix + form)
                copied += 1
            }
        }
        // The infinitive and the present participle, which carry no person code.
        for form in [rule.model, modelStem + "ant"] where verbs.contains(form) {
            verbs.insert(rule.prefix + form)
        }
        guard copied > 0 else {
            FileHandle.standardError.write(Data("verb override \(verb): no forms of \(rule.model)\n".utf8))
            exit(1)
        }
        verbOverrides += 1
    }
}

// MARK: - Ligature spellings

// Lexique writes œ as oe (soeur, coeur, oeuf), but learners type sœur. Apple's French
// spellchecker, the one the app runs, decides which oe spellings take the ligature: an oe
// spelling gains an œ twin only when the spellchecker accepts the œ form, so moelle and
// coefficient stay as they are. It accepts soeur as well as sœur, so the oe spelling is
// never tested. Both spellings are kept, and each œ entry's forms and verbs use œ too, so
// a suggestion matches the spelling the learner typed.

/// Returns true when Apple's French spellchecker finds nothing misspelled in the word.
func isAccepted(_ word: String) -> Bool {
    NSSpellChecker.shared.checkSpelling(
        of: word, startingAt: 0, language: "fr", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
    ).location == NSNotFound
}

let oeSpellings = Set(
    Array(nouns.keys) + Array(adjectives.keys) + adjectives.values.flatMap { $0 } + Array(verbs)
        + Array(participles.keys) + Array(conjugations.keys) + Array(others)
        + participles.values.flatMap { $0.map { $0[0] } } + conjugations.values.flatMap { $0.map { $0[0] } }
).filter { $0.contains("oe") }

// The oe spelling → its œ spelling, for every word the spellchecker writes with œ.
var ligatures: [String: String] = [:]
for spelling in oeSpellings.sorted() {
    let ligature = spelling.replacingOccurrences(of: "oe", with: "œ")
    if isAccepted(ligature) {
        ligatures[spelling] = ligature
    }
}

/// Returns the œ spelling of a word when it has one, or the word unchanged.
func withLigature(_ word: String) -> String {
    ligatures[word] ?? word
}

for (spelling, ligature) in ligatures {
    if let code = nouns[spelling] { nouns[ligature] = code }
    if verbs.contains(spelling) { verbs.insert(ligature) }
    if let entries = participles[spelling] { participles[ligature] = entries.map { [withLigature($0[0]), $0[1]] } }
    if let entries = conjugations[spelling] { conjugations[ligature] = entries.map { [withLigature($0[0]), $0[1]] } }
    if others.contains(spelling) { others.insert(ligature) }
}
for (lemma, forms) in adjectives where ligatures[lemma] != nil {
    adjectives[withLigature(lemma)] = forms.map(withLigature)
}

let adjectiveForms = Set(adjectives.values.flatMap { $0 })
let otherWords = others.subtracting(nouns.keys).subtracting(adjectiveForms).subtracting(verbs)

let file = LexiconFile(
    source: "Lexique 3.83, Boris New & Christophe Pallier, http://www.lexique.org",
    license: "CC BY-SA 4.0, https://creativecommons.org/licenses/by-sa/4.0/",
    generatedBy: "Tools/BuildLexicon.swift",
    nouns: nouns,
    adjectives: adjectives,
    verbs: verbs.sorted(),
    participles: participles,
    conjugations: conjugations,
    otherWords: otherWords.sorted()
)

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
let data = try encoder.encode(file)
try data.write(to: URL(fileURLWithPath: arguments[2]))

print("nouns \(nouns.count) (\(overridden) gender overrides) · adjective lemmas \(adjectives.count) (\(adjectiveOverrides) overrides) · verb forms \(verbs.count) · participles \(participles.count) · conjugated forms \(conjugations.count) · other words \(otherWords.count) · \(data.count / 1024) KB")
print("œ spellings added (\(ligatures.count)): " + ligatures.values.sorted().joined(separator: ", "))
