// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import XCTest
@testable import quiver_demo_coquille

final class LexiconTests: XCTestCase {

    // Only m, f and x name a gender, and only s, p and x a number; x means both.
    func testGenderAndNumberCodesAreStrict() throws {
        let feminineSingular = try XCTUnwrap(Lexicon.genderAndNumber("fs"))
        XCTAssertEqual(feminineSingular.gender, .feminine)
        XCTAssertEqual(feminineSingular.number, .singular)

        let both = try XCTUnwrap(Lexicon.genderAndNumber("xx"))
        XCTAssertNil(both.gender)
        XCTAssertNil(both.number)

        XCTAssertNil(Lexicon.genderAndNumber("zz"))
        XCTAssertNil(Lexicon.genderAndNumber("fz"))
        XCTAssertNil(Lexicon.genderAndNumber("qs"))
        XCTAssertNil(Lexicon.genderAndNumber("f"))
        XCTAssertNil(Lexicon.genderAndNumber("fsp"))
    }

    // A noun with a malformed code is left out, rather than read as every gender and number.
    func testMalformedNounCodesAreSkipped() throws {
        let file = Lexicon.File(
            source: "", license: "", generatedBy: "",
            nouns: ["chose": "fs", "truc": "zz"],
            adjectives: [:], verbs: [], participles: [:], conjugations: [:], otherWords: []
        )
        let lexicon = Lexicon(file: file)
        XCTAssertEqual(lexicon.noun("chose")?.gender, .feminine)
        XCTAssertNil(lexicon.noun("truc"))
    }
}
