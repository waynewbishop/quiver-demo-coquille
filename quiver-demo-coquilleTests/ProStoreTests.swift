// Copyright 2026 Arbutus Software Corporation. All rights reserved.
//
// Licensed under the PolyForm Noncommercial License 1.0.0. You may use, change and share
// this file for any noncommercial purpose. Selling it, or an app built from it, needs
// written permission. See LICENSE.md at the root of this repository, or
// https://polyformproject.org/licenses/noncommercial/1.0.0

import StoreKit
import StoreKitTest
import XCTest
@testable import quiver_demo_coquille

/// Drives `ProStore` against the local `Coquille.storekit` file: buy, trial, expire, refund.
@MainActor
final class ProStoreTests: XCTestCase {

    /// The local StoreKit file at the repository's root.
    private static let configuration = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Coquille.storekit")

    /// The StoreKit test session's tests are skipped by default: the session's purchases
    /// don't reliably reach `Transaction.currentEntitlements`, so they fail on the Mac and
    /// can't read the StoreKit file on an iPhone. The scripted tests below cover the same
    /// rules. Set COQUILLE_STOREKIT_TESTS=1 in the scheme to run them anyway.
    ///
    /// The StoreKit file is read from this Mac's checkout, so on an iPhone, which can't see
    /// the Mac's disk, they're skipped even then.
    private func makeSession() throws -> SKTestSession {
        guard ProcessInfo.processInfo.environment["COQUILLE_STOREKIT_TESTS"] == "1" else {
            throw XCTSkip("StoreKit session tests are off; the scripted tests cover the same rules. Set COQUILLE_STOREKIT_TESTS=1 to run them.")
        }
        guard FileManager.default.fileExists(atPath: Self.configuration.path(percentEncoded: false)) else {
            throw XCTSkip("Coquille.storekit isn't reachable on a device; StoreKit tests run on the simulator and the Mac.")
        }
        let session = try SKTestSession(contentsOf: Self.configuration)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        session.timeRate = .realTime
        addTeardownBlock {
            session.clearTransactions()
            session.resetToDefaultState()
        }
        return session
    }

    /// Refreshes until `done` holds or about eight seconds pass, since the test session
    /// applies an expiry or refund a moment after it's asked.
    private func refresh(_ store: ProStore, until done: (ProStore) -> Bool) async {
        for _ in 0..<80 {
            await store.refresh()
            if done(store) { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    // Access states decide Pro the way the plan says.
    func testWhichStatesGrantPro() {
        XCTAssertTrue(ProAccess.trial(ends: nil).hasPro)
        XCTAssertTrue(ProAccess.renewing(renews: nil).hasPro)
        XCTAssertTrue(ProAccess.cancelledButActive(expires: nil).hasPro)
        XCTAssertTrue(ProAccess.billingProblem.hasPro)
        XCTAssertFalse(ProAccess.free.hasPro)
        XCTAssertFalse(ProAccess.purchasePending.hasPro)
        XCTAssertFalse(ProAccess.expired(ended: nil).hasPro)
    }

    // With no purchase, the learner is Free. (Intro-offer eligibility isn't asserted: the test
    // session remembers a used offer between tests, so only real sandbox testing can prove it.)
    func testStartsFree() async throws {
        _ = try makeSession()
        let store = ProStore(listensForUpdates: false)
        await store.refresh()
        XCTAssertEqual(store.access, .free)
        XCTAssertTrue(store.hasLoaded)
    }

    // Buying starts the two-week trial.
    func testBuyingStartsTheTrial() async throws {
        let session = try makeSession()
        try await session.buyProduct(identifier: ProductIDs.annual)
        let store = ProStore(listensForUpdates: false)
        await refresh(store, until: { $0.hasPro })
        guard case .trial = store.access else { return XCTFail("Expected a trial, got \(store.access)") }
        XCTAssertTrue(store.hasPro)
    }

    // A purchase made through the same path as the paywall is verified, applied and finished.
    func testPaywallPurchasePathUnlocksAndFinishes() async throws {
        _ = try makeSession()
        let store = ProStore(listensForUpdates: false)
        await store.refresh()
        XCTAssertFalse(store.hasPro)
        let products = try await Product.products(for: [ProductIDs.annual])
        let product = try XCTUnwrap(products.first)
        let purchase = try await product.purchase()
        guard case .success(let verification) = purchase else {
            return XCTFail("The purchase didn't succeed")
        }
        try await store.handle(verification)
        XCTAssertTrue(store.hasPro)
        // A finished transaction no longer waits among the unfinished ones.
        var unfinished = 0
        for await _ in Transaction.unfinished { unfinished += 1 }
        XCTAssertEqual(unfinished, 0)
    }

    // A pending purchase survives a refresh, and Pro turning on clears it.
    func testPendingPurchaseSurvivesRefresh() async throws {
        let session = try makeSession()
        let store = ProStore(listensForUpdates: false)
        await store.refresh()
        store.notePurchasePending()
        await store.refresh()
        XCTAssertEqual(store.access, .purchasePending)
        try await session.buyProduct(identifier: ProductIDs.annual)
        await refresh(store, until: { $0.hasPro })
        XCTAssertTrue(store.hasPro)
        XCTAssertFalse(store.hasPendingPurchase)
    }

    // The gates stay open until the first look at the entitlements finishes.
    func testGatesStayOpenUntilLoaded() async throws {
        _ = try makeSession()
        let store = ProStore(listensForUpdates: false)
        XCTAssertTrue(store.grantsFeatures)
        await store.refresh()
        XCTAssertFalse(store.grantsFeatures)
    }

    // A refunded purchase ends Pro. (Expiry isn't tested here: the test session sometimes keeps a
    // trial active after `expireSubscription`, so it needs a real sandbox account.)
    func testRefundEndsPro() async throws {
        let session = try makeSession()
        try await session.buyProduct(identifier: ProductIDs.annual)
        let transaction = try XCTUnwrap(session.allTransactions().first)
        let store = ProStore(listensForUpdates: false)
        await refresh(store, until: { $0.hasPro })
        XCTAssertTrue(store.hasPro)
        try session.refundTransaction(identifier: transaction.identifier)
        await refresh(store, until: { !$0.hasPro })
        XCTAssertFalse(store.hasPro)
    }

    // Billing grace keeps Pro on after the renewal date passes. StoreKit's current
    // entitlements still list the subscription, though its expiration date is behind us,
    // so access must come from the entitlement, not from the date.
    func testBillingGraceKeepsPro() async throws {
        let session = try makeSession()
        session.billingGracePeriodIsEnabled = true
        session.shouldEnterBillingRetryOnRenewal = true
        try await session.buyProduct(identifier: ProductIDs.annual)
        let store = ProStore(listensForUpdates: false)
        await refresh(store, until: { $0.hasPro })
        XCTAssertTrue(store.hasPro)

        // The trial reaches its renewal, the payment fails, and the grace period begins.
        try session.forceRenewalOfSubscription(productIdentifier: ProductIDs.annual)
        await refresh(store, until: { $0.access == .billingProblem })
        // On a Mac the test session can renew instead of entering billing retry. The grace
        // logic itself is covered by testGraceAfterExpiryKeepsPro, which needs no session.
        if case .renewing = store.access {
            throw XCTSkip("The test session renewed instead of entering billing retry.")
        }
        XCTAssertEqual(store.access, .billingProblem)
        XCTAssertTrue(store.hasPro)
    }

    // MARK: - Decisions from scripted reads (no StoreKit session, so they run everywhere)

    private static let day: TimeInterval = 86_400

    private static func facts(id: UInt64 = 1, bought: Date = Date.now.addingTimeInterval(-86_400),
                              expires: Date? = Date.now.addingTimeInterval(13 * 86_400),
                              revoked: Date? = nil, trial: Bool = true) -> ProTransactionFacts {
        ProTransactionFacts(productID: ProductIDs.annual, originalID: id, purchaseDate: bought,
                            expirationDate: expires, revocationDate: revoked, isIntroductory: trial)
    }

    private static func status(_ state: ProStatusFacts.State, _ transaction: ProTransactionFacts = ProStoreTests.facts(),
                               renews: Bool? = true) -> ProStatusFacts {
        ProStatusFacts(state: state, transaction: transaction, willAutoRenew: renews)
    }

    // The Mac bug: a purchase is verified, then later reads list neither the entitlement nor
    // a status yet. Pro stays on.
    func testPurchaseThenEmptyReadsKeepsPro() async {
        let store = ProStore(listensForUpdates: false, read: { .empty })
        await store.refresh(includingFacts: Self.facts())
        guard case .trial = store.access else { return XCTFail("Expected a trial, got \(store.access)") }
        await store.refresh()
        await store.refresh()
        XCTAssertTrue(store.hasPro)
    }

    // Entitlements empty but the status says subscribed: Pro, and never "Pro ended".
    func testSubscribedStatusWithoutEntitlementIsPro() {
        let access = ProStore.resolve(entitlement: nil, statuses: [Self.status(.subscribed)], hasPendingPurchase: false)
        guard case .trial = access else { return XCTFail("Expected a trial, got \(access)") }
    }

    // In grace after the renewal date has passed, Pro stays on as a billing problem.
    func testGraceAfterExpiryKeepsPro() {
        let lapsed = Self.facts(expires: Date.now.addingTimeInterval(-Self.day), trial: false)
        let access = ProStore.resolve(entitlement: nil, statuses: [Self.status(.inGracePeriod, lapsed)], hasPendingPurchase: false)
        XCTAssertEqual(access, .billingProblem)
        XCTAssertTrue(access.hasPro)
    }

    // Billing retry outside grace doesn't grant Pro, and doesn't say it ended either.
    func testBillingRetryOutsideGraceIsNotPro() {
        let lapsed = Self.facts(expires: Date.now.addingTimeInterval(-Self.day), trial: false)
        let access = ProStore.resolve(entitlement: nil, statuses: [Self.status(.inBillingRetryPeriod, lapsed)], hasPendingPurchase: false)
        XCTAssertEqual(access, .free)
    }

    // Pro ends only when StoreKit says expired or revoked, with the matching date.
    func testExpiredOrRevokedEndsPro() {
        let end = Date.now.addingTimeInterval(-Self.day)
        let expired = ProStore.resolve(entitlement: nil,
                                       statuses: [Self.status(.expired, Self.facts(expires: end))], hasPendingPurchase: false)
        XCTAssertEqual(expired, .expired(ended: end))
        let refund = Date.now.addingTimeInterval(-60)
        let revoked = ProStore.resolve(entitlement: nil,
                                       statuses: [Self.status(.revoked, Self.facts(revoked: refund))], hasPendingPurchase: false)
        XCTAssertEqual(revoked, .expired(ended: refund))
    }

    // A refund verified after a purchase ends Pro, even though the purchase was kept.
    func testRefundAfterPurchaseEndsPro() async {
        let box = SnapshotBox()
        let store = ProStore(listensForUpdates: false, read: { box.snapshot })
        await store.refresh(includingFacts: Self.facts())
        XCTAssertTrue(store.hasPro)
        let refunded = Self.facts(revoked: .now)
        box.snapshot = ProSnapshot(entitlement: nil, statuses: [Self.status(.revoked, refunded)])
        await store.refresh(includingFacts: refunded)
        XCTAssertFalse(store.hasPro)
    }

    // A revoked status and a stale entitlement for the same purchase: the revocation wins.
    func testRevokedStatusBeatsStaleEntitlement() {
        let bought = Date.now.addingTimeInterval(-Self.day)
        let refund = Date.now.addingTimeInterval(-60)
        let access = ProStore.resolve(
            entitlement: Self.facts(bought: bought),
            statuses: [Self.status(.revoked, Self.facts(bought: bought, revoked: refund), renews: false)],
            hasPendingPurchase: false)
        XCTAssertEqual(access, .expired(ended: refund))
        XCTAssertFalse(access.hasPro)
    }

    // A verified revocation and a stale entitlement, with no status yet: Pro ends.
    func testVerifiedRevocationBeatsStaleEntitlement() async {
        let bought = Date.now.addingTimeInterval(-Self.day)
        let store = ProStore(listensForUpdates: false,
                             read: { ProSnapshot(entitlement: Self.facts(bought: bought), statuses: []) })
        await store.refresh()
        XCTAssertTrue(store.hasPro)
        await store.refresh(includingFacts: Self.facts(bought: bought, revoked: .now))
        XCTAssertFalse(store.hasPro)
    }

    // An older read that finishes last can't overwrite a newer purchase.
    func testOlderReadCantUndoNewerPurchase() async {
        let reader = ScriptedReader()
        let store = ProStore(listensForUpdates: false, read: { await reader.read() })
        let older = Task { await store.refresh() }
        await reader.waitForReads(1)
        let newer = Task { await store.refresh() }
        await reader.waitForReads(2)
        reader.answer(1, ProSnapshot(entitlement: nil, statuses: [Self.status(.subscribed)]))
        await newer.value
        XCTAssertTrue(store.hasPro)
        reader.answer(0, .empty)
        await older.value
        XCTAssertTrue(store.hasPro)
    }

    // An older read that finishes last can't overwrite a newer refund.
    func testOlderReadCantUndoNewerRefund() async {
        let reader = ScriptedReader()
        let store = ProStore(listensForUpdates: false, read: { await reader.read() })
        let older = Task { await store.refresh() }
        await reader.waitForReads(1)
        let newer = Task { await store.refresh() }
        await reader.waitForReads(2)
        reader.answer(1, ProSnapshot(entitlement: nil, statuses: [Self.status(.revoked, Self.facts(revoked: .now))]))
        await newer.value
        XCTAssertFalse(store.hasPro)
        reader.answer(0, ProSnapshot(entitlement: Self.facts(), statuses: []))
        await older.value
        XCTAssertFalse(store.hasPro)
    }
}

/// Holds what the next StoreKit read returns.
@MainActor
private final class SnapshotBox {
    var snapshot = ProSnapshot.empty
}

/// Answers each StoreKit read when the test says, so reads can finish out of order.
@MainActor
private final class ScriptedReader {
    private var waiting: [CheckedContinuation<ProSnapshot, Never>?] = []

    func read() async -> ProSnapshot {
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Waits until `count` reads have started.
    func waitForReads(_ count: Int) async {
        var tries = 0
        while waiting.count < count, tries < 1_000 {
            await Task.yield()
            tries += 1
        }
    }

    /// Finishes read number `index`, counting from zero, with `snapshot`.
    func answer(_ index: Int, _ snapshot: ProSnapshot) {
        waiting[index]?.resume(returning: snapshot)
        waiting[index] = nil
    }
}
