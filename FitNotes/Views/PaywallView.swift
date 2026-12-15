import SwiftUI
import StoreKit

/// Progressive Lift Pro paywall. Shows price, period, the free trial, auto-renewal and links to
/// the terms and privacy policy next to the purchase button (App Review guideline 3.1.2).
struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = ProStore.shared

    @State private var selectedID = ProStore.ProductID.yearly
    @State private var isWorking = false
    @State private var message: String?

    /// Apple's standard license agreement (the app uses it in App Store Connect).
    private let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    private let features: [(icon: String, text: String)] = [
        ("icloud", "Sync your workouts across your devices with iCloud"),
        ("chart.line.uptrend.xyaxis", "Insights for 90 days, this year and all time"),
        ("figure.strengthtraining.traditional", "Muscle recovery and muscle group breakdown"),
        ("target", "Goals for workouts, volume or a lift"),
        ("sparkles", "Your Year in Review"),
        ("list.bullet.rectangle", "Unlimited routines (free: \(ProStore.freeRoutineLimit))")
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                Color.primaryBg.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        header
                        featureList
                        if store.isPro {
                            unlockedNote
                        } else {
                            planPicker
                            purchaseButton
                            disclosure
                        }
                        footerLinks
                    }
                    .padding(20)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                        .foregroundColor(.textSecondary)
                }
            }
            .alert("Progressive Lift Pro", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
            .task {
                if store.products.isEmpty { await store.loadProducts() }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Progressive Lift Pro")
                .font(.system(size: 28, weight: .bold))
                .foregroundColor(.textPrimary)
            Text("Logging, next-weight suggestions, PRs and the rest timer are free. Pro adds the rest.")
                .font(.system(size: 15))
                .foregroundColor(.textSecondary)
        }
        .padding(.top, 8)
    }

    private var featureList: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(features, id: \.text) { feature in
                HStack(spacing: 12) {
                    Image(systemName: feature.icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.accentPrimary)
                        .frame(width: 24)
                    Text(feature.text)
                        .font(.system(size: 15))
                        .foregroundColor(.textPrimary)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondaryBg)
        .cornerRadius(16)
    }

    private var unlockedNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Pro is active. Thank you!", systemImage: "checkmark.seal.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.accentSuccess)
            if store.syncStartsNextLaunch {
                Text("iCloud sync starts the next time you open the app.")
                    .font(.system(size: 14))
                    .foregroundColor(.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var planPicker: some View {
        if store.products.isEmpty {
            HStack {
                ProgressView()
                Text("Loading prices…")
                    .font(.system(size: 14))
                    .foregroundColor(.textSecondary)
            }
        } else {
            VStack(spacing: 10) {
                ForEach(store.products, id: \.id) { product in
                    planRow(product)
                }
            }
        }
    }

    private func planRow(_ product: Product) -> some View {
        let selected = selectedID == product.id
        return Button {
            selectedID = product.id
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(planTitle(product))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.textPrimary)
                    Text(planDetail(product))
                        .font(.system(size: 13))
                        .foregroundColor(.textSecondary)
                }
                Spacer()
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 20))
                    .foregroundColor(selected ? .accentPrimary : .textTertiary)
            }
            .padding(16)
            .background(Color.secondaryBg)
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(selected ? Color.accentPrimary : Color.white.opacity(0.06), lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var purchaseButton: some View {
        Button {
            Task { await buy() }
        } label: {
            HStack {
                if isWorking { ProgressView().tint(.textInverse) }
                Text(buttonTitle)
                    .font(.buttonFont)
            }
            .foregroundColor(.textInverse)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(
                LinearGradient(colors: [.accentPrimary, .accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .cornerRadius(16)
        }
        .disabled(isWorking || selectedProduct == nil)
    }

    /// The terms of the selected plan, in full, next to the button.
    private var disclosure: some View {
        Text(disclosureText)
            .font(.system(size: 12))
            .foregroundColor(.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var footerLinks: some View {
        HStack(spacing: 16) {
            Button("Restore Purchases") { Task { await restore() } }
            Link("Terms of Use", destination: termsURL)
            if let privacy = AppInfo.privacyPolicyURL {
                Link("Privacy Policy", destination: privacy)
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundColor(.textSecondary)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    // MARK: - Text

    private var selectedProduct: Product? { store.product(selectedID) }

    private func hasTrial(_ product: Product) -> Bool {
        store.isTrialEligible && product.subscription?.introductoryOffer?.paymentMode == .freeTrial
    }

    private func periodText(_ product: Product) -> String {
        guard let period = product.subscription?.subscriptionPeriod else { return "" }
        switch period.unit {
        case .month: return period.value == 1 ? "month" : "\(period.value) months"
        case .year: return period.value == 1 ? "year" : "\(period.value) years"
        case .week: return period.value == 1 ? "week" : "\(period.value) weeks"
        case .day: return period.value == 1 ? "day" : "\(period.value) days"
        @unknown default: return ""
        }
    }

    private func trialText(_ product: Product) -> String {
        guard let offer = product.subscription?.introductoryOffer else { return "" }
        let p = offer.period
        switch p.unit {
        case .day: return "\(p.value)-day"
        case .week: return "\(p.value * 7)-day"
        case .month: return "\(p.value)-month"
        case .year: return "\(p.value)-year"
        @unknown default: return ""
        }
    }

    private func trialDuration(_ product: Product) -> String {
        guard let p = product.subscription?.introductoryOffer?.period else { return "" }
        switch p.unit {
        case .day: return p.value == 1 ? "1 day" : "\(p.value) days"
        case .week: return "\(p.value * 7) days"
        case .month: return p.value == 1 ? "1 month" : "\(p.value) months"
        case .year: return p.value == 1 ? "1 year" : "\(p.value) years"
        @unknown default: return ""
        }
    }

    private func planTitle(_ product: Product) -> String {
        switch product.id {
        case ProStore.ProductID.monthly: return "Monthly"
        case ProStore.ProductID.yearly: return "Yearly"
        default: return "Lifetime"
        }
    }

    private func planDetail(_ product: Product) -> String {
        if product.subscription == nil {
            return "\(product.displayPrice) once. No subscription."
        }
        let price = "\(product.displayPrice) per \(periodText(product))"
        return hasTrial(product) ? "\(trialText(product)) free trial, then \(price)" : price
    }

    private var buttonTitle: String {
        guard let product = selectedProduct else { return "Continue" }
        if product.subscription == nil { return "Buy Lifetime for \(product.displayPrice)" }
        return hasTrial(product) ? "Start \(trialText(product)) Free Trial" : "Subscribe for \(product.displayPrice)"
    }

    private var disclosureText: String {
        guard let product = selectedProduct else { return "" }
        if product.subscription == nil {
            return "One payment of \(product.displayPrice), charged to your Apple Account. Pro stays unlocked; there is no renewal."
        }
        let price = "\(product.displayPrice) per \(periodText(product))"
        let start = hasTrial(product)
            ? "Free for \(trialDuration(product)), then \(price). You are charged only when the trial ends, unless you cancel before then."
            : "\(price), charged to your Apple Account when you confirm."
        return start + " The subscription renews automatically at \(price) unless you cancel it at least 24 hours before the end of the current period. Manage or cancel it in Settings > [your name] > Subscriptions."
    }

    // MARK: - Actions

    private func buy() async {
        guard let product = selectedProduct else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            switch try await store.purchase(product) {
            case .purchased:
                if store.syncStartsNextLaunch {
                    message = "Pro is unlocked. iCloud sync starts the next time you open the app."
                } else {
                    dismiss()
                }
            case .pending:
                message = "Your purchase is waiting for approval. Pro unlocks when it is approved."
            case .cancelled:
                break
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func restore() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let restored = try await store.restore()
            message = restored ? "Pro is restored." : "No Pro purchase was found for this Apple Account."
        } catch {
            message = error.localizedDescription
        }
    }
}
