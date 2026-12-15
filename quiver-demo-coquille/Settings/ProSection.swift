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

import StoreKit
import SwiftUI

/// What the Pro section can put on screen: the paywall, subscription management, offer
/// code redemption and the Restore Purchases alert.
///
/// Settings presents all four from its `Form` with `proPresentations(_:store:)`, since a
/// presentation modifier on a `Section` is copied onto every row, and the copies fight
/// over one flag: the paywall opened and closed at once.
struct ProPresentations {
    var showsPaywall = false
    var showsManage = false
    var showsRedeem = false
    /// Why Restore Purchases failed, for the alert.
    var restoreFailure: String?
    /// What a finished Restore Purchases found, for the confirmation.
    var restoreResult: String?
}

/// The top section of Settings: the learner's plan and what it allows, one layout per
/// state `ProStore` publishes.
struct ProSection: View {

    let store: ProStore
    let journal: Journal
    @Binding var presentations: ProPresentations
    #if os(macOS)
    @Environment(\.openURL) private var openURL
    #endif

    var body: some View {
        Section {
            rows
        } header: {
            Text("Coquille Pro")
        } footer: {
            Text(footer)
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private var rows: some View {
        switch store.access {
        case .trial(let ends):
            LabeledContent("Plan", value: "Pro · Free Trial")
            LabeledContent("Trial Ends", value: dateText(ends))
            manageButton
        case .renewing(let renews):
            LabeledContent("Plan", value: "Coquille Pro · Annual")
            LabeledContent("Renews", value: dateText(renews))
            LabeledContent("Journal Entries", value: "Unlimited")
            manageButton
            restoreButton
        case .cancelledButActive(let expires):
            LabeledContent("Plan", value: "Coquille Pro")
            LabeledContent("Expires", value: dateText(expires))
            manageButton
        case .billingProblem:
            LabeledContent("Plan", value: "Coquille Pro")
            LabeledContent("Payment") {
                Text("Didn't go through").foregroundStyle(.red)
            }
            Button("Update Payment…", action: manageSubscription)
                .fontWeight(.semibold)
        case .purchasePending:
            LabeledContent("Plan", value: "Free")
            LabeledContent("Pro Purchase", value: "Pending")
            restoreButton
        case .free, .expired:
            freeRows
        }
    }

    /// The Free and Pro-ended layouts: the plan, the entry meter, and the ways to upgrade.
    @ViewBuilder
    private var freeRows: some View {
        if case .expired(let ended) = store.access {
            LabeledContent("Plan", value: ended.map { "Free · Pro ended \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "Free · Pro ended")
        } else {
            LabeledContent("Plan", value: "Free")
        }
        EntryMeter(allowance: EntryAllowance(savedCount: journal.entries.count))
        // The paywall shows the price and any trial the App Store offers this learner.
        Button("See Coquille Pro…") {
            presentations.showsPaywall = true
        }
        .fontWeight(.semibold)
        Button("Redeem Code…") { presentations.showsRedeem = true }
        restoreButton
    }

    private var manageButton: some View {
        Button("Manage Subscription…", action: manageSubscription)
    }

    /// Opens the system's subscription management: a sheet on iPhone and iPad, and the
    /// App Store's subscriptions page on the Mac.
    private func manageSubscription() {
        #if os(macOS)
        if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
        #else
        presentations.showsManage = true
        #endif
    }

    private var restoreButton: some View {
        Button("Restore Purchases") {
            Task {
                do {
                    try await store.restore()
                    presentations.restoreResult = store.hasPro
                        ? "Coquille Pro is active on this device."
                        : "No Coquille Pro purchase was found for this Apple Account."
                } catch {
                    presentations.restoreFailure = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Text

    /// A date as Settings shows it, or a dash when StoreKit doesn't give one.
    private func dateText(_ date: Date?) -> String {
        date?.formatted(date: .abbreviated, time: .omitted) ?? "—"
    }

    /// The line under the rows, which explains the state.
    private var footer: String {
        switch store.access {
        case .trial(let ends):
            let date = dateText(ends)
            return "Cancel at least a day before \(date) and you won't be charged. Your entries stay either way."
        case .renewing:
            return "Your Apple Account manages the subscription. Progress stats stay on each device."
        case .cancelledButActive(let expires):
            return "Pro stays on until \(dateText(expires)). After that, every entry you wrote stays visible, editable and exportable."
        case .billingProblem:
            return "Pro stays on while Apple tries again. Update the payment method in your Apple Account to keep it."
        case .purchasePending:
            return "This purchase needs another step before Pro turns on, such as an approval. Pro turns on as soon as it's complete."
        case .free, .expired:
            return freeFooter
        }
    }

    /// The Free and Pro-ended footer. It never repeats the learner's entry count: the
    /// meter says whether a slot is left, and a restore already confirmed how many came back.
    private var freeFooter: String {
        let limit = EntryAllowance.freeLimit
        if EntryAllowance(savedCount: journal.entries.count).isFull {
            return "Free saves up to \(limit) entries. Every entry you have stays here to read, edit and export. Pro saves as many as you write."
        }
        return "Free saves up to \(limit) entries. Deleting one frees a slot."
    }
}

/// The free plan's entries meter: how many of the free slots are left, as a bar, or
/// "Limit reached" with no bar once none is left.
private struct EntryMeter: View {

    let allowance: EntryAllowance

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Journal Entries", value: allowance.summary)
            if !allowance.isFull {
                // The bar shows slots left, so it empties as the label counts down.
                ProgressView(value: Double(allowance.slotsLeft), total: Double(allowance.limit))
                    .tint(.accentColor)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Presents what the Pro section asks for. Apply it once, to the Settings `Form`.
    func proPresentations(_ presentations: Binding<ProPresentations>, store: ProStore) -> some View {
        modifier(ProPresentationsModifier(presentations: presentations, store: store))
    }
}

/// The paywall, subscription management, offer code redemption and restore alert, attached
/// to a single view.
private struct ProPresentationsModifier: ViewModifier {

    @Binding var presentations: ProPresentations
    let store: ProStore

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $presentations.showsPaywall) {
                PaywallView(store: store)
                    .tint(.brand)
            }
            #if !os(macOS)
            .manageSubscriptionsSheet(isPresented: $presentations.showsManage, subscriptionGroupID: ProductIDs.groupID)
            #endif
            .offerCodeRedemption(options: [], isPresented: $presentations.showsRedeem) { _ in }
            .alert("Purchases couldn't be restored", isPresented: showsRestoreFailure) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(presentations.restoreFailure ?? "")
            }
            .alert("Restore Purchases", isPresented: showsRestoreResult) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(presentations.restoreResult ?? "")
            }
    }

    private var showsRestoreFailure: Binding<Bool> {
        Binding(get: { presentations.restoreFailure != nil }, set: { if !$0 { presentations.restoreFailure = nil } })
    }

    private var showsRestoreResult: Binding<Bool> {
        Binding(get: { presentations.restoreResult != nil }, set: { if !$0 { presentations.restoreResult = nil } })
    }
}
