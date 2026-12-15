// Copyright 2026 Wayne W Bishop. All rights reserved.
//
//
// Licensed under the Apache License, Version 2.0 (the "License"); you may not use this
// file except in compliance with the License. You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software distributed under
// the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF
// ANY KIND, either express or implied. See the License for the specific language governing
// permissions and limitations under the License.

import Foundation
import Observation
import StoreKit

/// What `ProStore` needs to know about one subscription transaction, as plain values, so the
/// decision can be tested without StoreKit.
nonisolated struct ProTransactionFacts: Equatable, Sendable {
    var productID: String
    var originalID: UInt64
    var purchaseDate: Date
    var expirationDate: Date?
    var revocationDate: Date?
    /// Whether it's in the free introductory period.
    var isIntroductory: Bool

    init(productID: String, originalID: UInt64, purchaseDate: Date, expirationDate: Date?,
         revocationDate: Date? = nil, isIntroductory: Bool) {
        self.productID = productID
        self.originalID = originalID
        self.purchaseDate = purchaseDate
        self.expirationDate = expirationDate
        self.revocationDate = revocationDate
        self.isIntroductory = isIntroductory
    }

    init(_ transaction: Transaction) {
        self.init(productID: transaction.productID,
                  originalID: transaction.originalID,
                  purchaseDate: transaction.purchaseDate,
                  expirationDate: transaction.expirationDate,
                  revocationDate: transaction.revocationDate,
                  isIntroductory: transaction.offer?.type == .introductory)
    }
}

/// One verified subscription status, as plain values.
nonisolated struct ProStatusFacts: Equatable, Sendable {

    /// StoreKit's renewal state, as an enum that can be switched over.
    nonisolated enum State: Equatable, Sendable {
        case subscribed, inGracePeriod, inBillingRetryPeriod, expired, revoked, unknown

        init(_ state: Product.SubscriptionInfo.RenewalState) {
            switch state {
            case .subscribed: self = .subscribed
            case .inGracePeriod: self = .inGracePeriod
            case .inBillingRetryPeriod: self = .inBillingRetryPeriod
            case .expired: self = .expired
            case .revoked: self = .revoked
            default: self = .unknown
            }
        }
    }

    var state: State
    var transaction: ProTransactionFacts
    /// Whether it will renew, or nil when the renewal info couldn't be verified.
    var willAutoRenew: Bool?
}

/// One read of StoreKit: the newest entitling transaction and the verified statuses.
nonisolated struct ProSnapshot: Equatable, Sendable {
    var entitlement: ProTransactionFacts?
    var statuses: [ProStatusFacts]

    /// Nothing listed yet.
    static let empty = ProSnapshot(entitlement: nil, statuses: [])
}

/// Owns the learner's Coquille Pro state, the way `StatsStore` and `Journal` own theirs.
///
/// Views ask one question, `hasPro`, and never talk to StoreKit themselves. StoreKit 2
/// checks every transaction on the device, so there is no server. It also keeps the
/// entitlements, so a launch with no network still sees Pro.
///
/// Pro comes from the verified current entitlements, or, when those come back empty (as
/// they can on a Mac right after a purchase), from a verified status that says subscribed
/// or in grace. The status also adds detail: a trial, a renewal date, a cancellation or a
/// billing problem. Pro ends only when StoreKit reports the subscription expired or revoked.
@MainActor
@Observable
final class ProStore {

    /// Where the learner stands now.
    private(set) var access: ProAccess = .free
    /// Whether the first look at the entitlements has finished.
    private(set) var hasLoaded = false
    /// Whether a purchase is waiting on another step, kept apart from `access` so a
    /// refresh can't erase it. It clears when Pro turns on.
    private(set) var hasPendingPurchase = false

    /// Whether Pro features are on.
    var hasPro: Bool { access.hasPro }

    /// Whether the gates should let a feature through: the learner has Pro, or the first
    /// look at the entitlements hasn't finished, so a paying learner never sees the paywall
    /// or the free limit for a moment at launch.
    var grantsFeatures: Bool { hasPro || !hasLoaded }

    @ObservationIgnored private var listeners: [Task<Void, Never>] = []
    /// Reads StoreKit. Tests pass their own, to control what each read sees and when.
    @ObservationIgnored private let read: @MainActor () async -> ProSnapshot
    /// Counts the refreshes started, so only the newest may write `access`.
    @ObservationIgnored private var refreshGeneration = 0
    /// The newest purchase verified while the app runs, kept until StoreKit's own lists
    /// catch up or show it ended, so a read that doesn't list it yet can't take Pro away.
    @ObservationIgnored private var recentPurchase: ProTransactionFacts?
    /// Refunds and revocations verified while the app runs, by original ID, so an
    /// entitlement StoreKit still lists for that purchase can't keep Pro on.
    @ObservationIgnored private var revocations: [UInt64: ProTransactionFacts] = [:]

    /// Starts listening for transactions and status changes, then reads the current state.
    ///
    /// Pass `listensForUpdates: false` in tests that drive `refresh()` themselves, and
    /// `read` to replace StoreKit with scripted answers.
    init(listensForUpdates: Bool = true,
         read: @escaping @MainActor () async -> ProSnapshot = { await ProStore.readStoreKit() }) {
        self.read = read
        guard listensForUpdates else { return }
        // The sequences are made before the first refresh, so nothing that arrives while
        // it runs is missed.
        let transactions = Transaction.updates
        let statuses = Product.SubscriptionInfo.Status.updates
        listeners = [
            Task { [weak self] in
                await self?.refresh()
            },
            // Transactions are consumed from launch, so the first refresh can't hold them up.
            Task { [weak self] in
                for await result in transactions {
                    guard let self else { return }
                    try? await self.handle(result)
                }
            },
            Task { [weak self] in
                for await _ in statuses {
                    guard let self else { return }
                    await self.refresh()
                }
            }
        ]
    }

    deinit {
        listeners.forEach { $0.cancel() }
    }

    // MARK: - Completing transactions

    /// Thrown when StoreKit can't verify a transaction, so Pro isn't turned on for it.
    struct UnverifiedTransaction: LocalizedError {
        var errorDescription: String? {
            "The App Store couldn't verify this purchase. Try Restore Purchases, or contact Apple Support if you were charged."
        }
    }

    /// The one place a transaction is completed, for a purchase made in the paywall and for
    /// one that arrives on its own, such as a renewal, a refund or a purchase on another
    /// device: verify it, apply the access it gives, then finish it.
    ///
    /// - Throws: `UnverifiedTransaction` when StoreKit can't verify it. The transaction is
    ///   left unfinished, so StoreKit offers it again.
    func handle(_ result: VerificationResult<Transaction>) async throws {
        guard case .verified(let transaction) = result else { throw UnverifiedTransaction() }
        await refresh(including: transaction)
        await transaction.finish()
    }

    // MARK: - Reading the state

    /// Reads the entitlements and the subscription's status again. A transaction just
    /// verified counts at once, without waiting for StoreKit's lists to show it.
    func refresh(including verified: Transaction? = nil) async {
        await refresh(includingFacts: verified.map { ProTransactionFacts($0) })
    }

    /// Notes a just-verified transaction, reads StoreKit, then writes the result, unless a
    /// newer refresh started meanwhile. Then the newer one decides, so an older read that
    /// finishes last can't overwrite a newer purchase or refund.
    func refresh(includingFacts verified: ProTransactionFacts?) async {
        if let verified { note(verified) }
        refreshGeneration += 1
        let generation = refreshGeneration
        let snapshot = await read()
        guard generation == refreshGeneration else { return }
        apply(snapshot)
    }

    /// Keeps a purchase that grants Pro, and forgets one that a refund or revocation ended.
    private func note(_ transaction: ProTransactionFacts) {
        guard transaction.productID == ProductIDs.annual else { return }
        if transaction.revocationDate != nil {
            revocations[transaction.originalID] = transaction
        }
        if Self.isEntitling(transaction) {
            if recentPurchase == nil || transaction.purchaseDate >= recentPurchase!.purchaseDate {
                recentPurchase = transaction
            }
        } else if recentPurchase?.originalID == transaction.originalID {
            recentPurchase = nil
        }
    }

    /// Writes the access a read gives, counting a recent purchase StoreKit doesn't list yet.
    private func apply(_ snapshot: ProSnapshot) {
        var entitlement = snapshot.entitlement
        // A stale entitlement for a purchase since refunded or revoked doesn't count.
        if let listed = entitlement, let revoked = revocations[listed.originalID],
           revoked.purchaseDate >= listed.purchaseDate {
            entitlement = nil
        }
        if let recent = recentPurchase {
            let endedSince = snapshot.statuses.contains {
                $0.transaction.originalID == recent.originalID
                    && ($0.state == .expired || $0.state == .revoked)
                    && $0.transaction.purchaseDate >= recent.purchaseDate
            }
            let caughtUp = snapshot.entitlement.map {
                $0.originalID == recent.originalID && $0.purchaseDate >= recent.purchaseDate
            } ?? false
            if endedSince || caughtUp || !Self.isEntitling(recent) {
                recentPurchase = nil
            } else if entitlement == nil || recent.purchaseDate > entitlement!.purchaseDate {
                entitlement = recent
            }
        }
        access = Self.resolve(entitlement: entitlement, statuses: snapshot.statuses,
                              hasPendingPurchase: hasPendingPurchase)
        if access.hasPro { hasPendingPurchase = false }
        hasLoaded = true
    }

    /// Reads StoreKit once: the newest verified, unrevoked entitlement for the annual
    /// subscription, and the verified statuses of its group.
    static func readStoreKit() async -> ProSnapshot {
        var latest: ProTransactionFacts?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            let facts = ProTransactionFacts(transaction)
            guard isEntitling(facts, checksExpiry: false) else { continue }
            if latest == nil || facts.purchaseDate > latest!.purchaseDate { latest = facts }
        }
        let statuses = (try? await Product.SubscriptionInfo.status(for: ProductIDs.groupID)) ?? []
        let verified = statuses.compactMap { status -> ProStatusFacts? in
            guard case .verified(let transaction) = status.transaction else { return nil }
            var willAutoRenew: Bool?
            if case .verified(let info) = status.renewalInfo { willAutoRenew = info.willAutoRenew }
            return ProStatusFacts(state: ProStatusFacts.State(status.state),
                                  transaction: ProTransactionFacts(transaction),
                                  willAutoRenew: willAutoRenew)
        }
        return ProSnapshot(entitlement: latest, statuses: verified)
    }

    /// Whether a transaction is the annual subscription, not revoked and, when `checksExpiry`
    /// is true, not expired.
    ///
    /// StoreKit's current entitlements already leave out lapsed subscriptions and keep one in
    /// billing grace, whose expiration date has passed, so they skip the date check, as do
    /// statuses, whose state says whether the subscription is active. Only a transaction
    /// that arrives on its own is checked against the date.
    static func isEntitling(_ transaction: ProTransactionFacts, checksExpiry: Bool = true, now: Date = .now) -> Bool {
        guard transaction.productID == ProductIDs.annual, transaction.revocationDate == nil else { return false }
        if checksExpiry, let expires = transaction.expirationDate, expires <= now { return false }
        return true
    }

    /// Decides the learner's access from one read.
    ///
    /// An entitlement grants Pro. Without one, a verified status that says subscribed or in
    /// grace still grants it; billing retry alone doesn't, since Apple has stopped access
    /// then. Pro is said to have ended only when a status says expired or revoked.
    static func resolve(entitlement: ProTransactionFacts?, statuses: [ProStatusFacts],
                        hasPendingPurchase: Bool) -> ProAccess {
        // An entitlement the matching status says has since been revoked or has expired is
        // stale: StoreKit's lists can disagree for a moment, and the ending wins.
        let entitlement = entitlement.flatMap { listed -> ProTransactionFacts? in
            let ended = statuses.contains {
                $0.transaction.originalID == listed.originalID
                    && ($0.state == .revoked || $0.state == .expired)
                    && $0.transaction.purchaseDate >= listed.purchaseDate
            }
            return ended ? nil : listed
        }

        if let entitlement {
            // Entitled: describe it from the status that matches, or plainly if there is none.
            let match = statuses.first { $0.transaction.originalID == entitlement.originalID }
            if match?.state == .inGracePeriod || match?.state == .inBillingRetryPeriod {
                return .billingProblem
            }
            return describe(entitlement, willAutoRenew: match?.willAutoRenew)
        }

        let active = statuses.first {
            ($0.state == .subscribed || $0.state == .inGracePeriod)
                && isEntitling($0.transaction, checksExpiry: false)
        }
        if let active {
            if active.state == .inGracePeriod { return .billingProblem }
            return describe(active.transaction, willAutoRenew: active.willAutoRenew)
        }

        if hasPendingPurchase { return .purchasePending }
        if let ended = statuses.first(where: { $0.state == .expired || $0.state == .revoked }) {
            return .expired(ended: ended.transaction.revocationDate ?? ended.transaction.expirationDate)
        }
        return .free
    }

    /// Describes an active subscription. Cancelled comes before trial: a cancelled trial
    /// won't charge, so it must not say "Cancel before…".
    private static func describe(_ transaction: ProTransactionFacts, willAutoRenew: Bool?) -> ProAccess {
        if willAutoRenew == false { return .cancelledButActive(expires: transaction.expirationDate) }
        if transaction.isIntroductory { return .trial(ends: transaction.expirationDate) }
        return .renewing(renews: transaction.expirationDate)
    }

    // MARK: - Buying and restoring

    /// Syncs with the App Store, for Restore Purchases, then reads the state again.
    func restore() async throws {
        try await AppStore.sync()
        await refresh()
    }

    /// Notes that a purchase is pending, since StoreKit reports it only at the moment of
    /// buying. It stays until Pro turns on or the learner restores.
    func notePurchasePending() {
        guard !hasPro else { return }
        hasPendingPurchase = true
        access = .purchasePending
    }
}
