import Foundation
import StoreKit
import SwiftData
import SwiftUI

/// Progressive Lift Pro: two auto-renewing subscriptions (monthly, yearly, each with a 14-day
/// free trial set up in App Store Connect) and a one-time lifetime unlock.
///
/// Pro unlocks iCloud sync, Insights beyond 30 days, muscle recovery and muscle groups,
/// goals, Year in Review and more than `freeRoutineLimit` routines. Logging, progression,
/// PRs, the rest timer, the plate calculator and CSV export stay free.
@MainActor
final class ProStore: ObservableObject {
    static let shared = ProStore()

    enum ProductID {
        static let monthly = "com.fitnotes.premium.monthly"
        static let yearly = "com.fitnotes.premium.yearly"
        static let lifetime = "com.fitnotes.premium.lifetime"
        static let all = [monthly, yearly, lifetime]
    }

    /// Routines a free user can keep. Existing routines over the limit are never deleted.
    nonisolated static let freeRoutineLimit = 3

    /// Last known entitlement, cached so launch-time decisions (the iCloud store) don't wait
    /// on StoreKit and work offline.
    nonisolated static let cachedProKey = "proAccessCached"

    #if DEBUG
    /// DEBUG launch arguments for screenshots and testing: force Pro on or off.
    nonisolated static let forceUnlockedArgument = "-proUnlocked"
    nonisolated static let forceLockedArgument = "-proLocked"
    #endif

    /// Read before the ModelContainer is built (see `CloudSync.isEnabled`).
    nonisolated static var cachedIsPro: Bool {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains(forceUnlockedArgument) { return true }
        if args.contains(forceLockedArgument) { return false }
        #endif
        return UserDefaults.standard.bool(forKey: cachedProKey)
    }

    @Published private(set) var isPro: Bool
    @Published private(set) var products: [Product] = []
    @Published private(set) var isTrialEligible = true
    /// True after a purchase in this session turned Pro on while the store was opened without
    /// iCloud. Sync starts on the next launch.
    @Published private(set) var syncStartsNextLaunch = false

    private var updatesTask: Task<Void, Never>?
    private let launchedWithPro: Bool

    private init() {
        let cached = ProStore.cachedIsPro
        isPro = cached
        launchedWithPro = cached
    }

    /// Call once at launch.
    func start() {
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update {
                    await transaction.finish()
                }
                await self?.refreshEntitlements()
            }
        }
        Task {
            await loadProducts()
            await refreshEntitlements()
        }
    }

    func loadProducts() async {
        do {
            let loaded = try await Product.products(for: ProductID.all)
            let order = ProductID.all
            products = loaded.sorted { (order.firstIndex(of: $0.id) ?? 0) < (order.firstIndex(of: $1.id) ?? 0) }
            if let yearly = product(ProductID.yearly) {
                isTrialEligible = await yearly.subscription?.isEligibleForIntroOffer ?? false
            }
        } catch {
            print("ProStore: could not load products: \(error)")
        }
    }

    func product(_ id: String) -> Product? {
        products.first { $0.id == id }
    }

    /// Reads current entitlements: an active (or in billing grace) subscription, or the lifetime unlock.
    func refreshEntitlements() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  ProductID.all.contains(transaction.productID),
                  transaction.revocationDate == nil else { continue }
            active = true
        }
        setPro(active)
    }

    enum PurchaseOutcome { case purchased, cancelled, pending }

    func purchase(_ product: Product) async throws -> PurchaseOutcome {
        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            guard case .verified(let transaction) = verification else {
                throw ProStoreError.unverified
            }
            await transaction.finish()
            await refreshEntitlements()
            return .purchased
        case .userCancelled:
            return .cancelled
        case .pending:
            return .pending
        @unknown default:
            return .cancelled
        }
    }

    /// Returns true if Pro is active after syncing with the App Store.
    func restore() async throws -> Bool {
        try await AppStore.sync()
        await refreshEntitlements()
        return isPro
    }

    private func setPro(_ value: Bool) {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains(ProStore.forceUnlockedArgument) || args.contains(ProStore.forceLockedArgument) { return }
        #endif
        UserDefaults.standard.set(value, forKey: ProStore.cachedProKey)
        if value && !launchedWithPro && CloudSync.userWantsSync {
            syncStartsNextLaunch = true
        }
        if isPro != value { isPro = value }
    }

    /// Free users can add a routine while they have fewer than `freeRoutineLimit`.
    func canAddRoutine(modelContext: ModelContext) -> Bool {
        if isPro { return true }
        let count = (try? modelContext.fetchCount(FetchDescriptor<Routine>())) ?? 0
        return count < ProStore.freeRoutineLimit
    }
}

enum ProStoreError: LocalizedError {
    case unverified
    var errorDescription: String? { "The App Store could not verify this purchase. Please try again." }
}

// MARK: - Shared locked-feature UI

/// A card shown in place of a Pro feature. Tapping it opens the paywall.
struct ProLockedCard: View {
    let title: String
    let subtitle: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.accentPrimary)
                    .frame(width: 36, height: 36)
                    .background(Color.accentPrimary.opacity(0.12))
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Text("PRO")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.accentPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.accentPrimary.opacity(0.6), lineWidth: 1))
            }
            .padding(16)
            .background(Color.secondaryBg)
            .cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.06), lineWidth: 1))
        }
        .buttonStyle(PlainButtonStyle())
    }
}
