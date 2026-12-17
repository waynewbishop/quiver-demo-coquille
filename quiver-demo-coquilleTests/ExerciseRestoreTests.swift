// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import XCTest
@testable import quiver_demo_coquille

@MainActor
final class ExerciseRestoreTests: XCTestCase {

    // An unsaved exercise keeps its title and hint across a relaunch, until the draft is replaced.
    func testExerciseDetailsSurviveARelaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "CoquilleTests-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "CoquilleTests-\(UUID().uuidString)"))
        let workspace = Workspace(folderURL: folder.appending(path: "Workspace"), defaults: defaults)
        let journal = Journal(folderURL: folder.appending(path: "Journal"))

        /// A model as a fresh launch creates it, with last time's writing put back.
        func relaunch() -> EditorModel {
            let model = EditorModel(stats: StatsStore(fileURL: nil), journal: journal, workspace: workspace)
            model.restore()
            return model
        }

        let first = relaunch()
        first.newEntry(for: ExercisePrompt(title: "Ouvert ou fermé", prompts: ["Is it open?"], hint: "c'était"))
        first.saveNow()

        let second = relaunch()
        XCTAssertEqual(second.exerciseTitle, "Ouvert ou fermé")
        XCTAssertEqual(second.exerciseHint, "c'était")

        second.startNew()
        second.saveNow()
        let third = relaunch()
        XCTAssertNil(third.exerciseTitle)
        XCTAssertNil(third.exerciseHint)
    }
}
