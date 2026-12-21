import OSLog
import StoreKit
import SwiftUI

struct ProUpgradeSheet: View {
    @EnvironmentObject private var entitlementManager: EntitlementManager
    private let logger = Logger(subsystem: "FormationFlow", category: "ProUpgrade")
    @Environment(\.dismiss) private var dismiss

    @State private var purchaseState: PurchaseState = .idle
    @State private var isRestoring = false
    @State private var restoreAlertMessage: String?
    @State private var product: Product?

    enum PurchaseState {
        case idle
        case loading
        case pending
        case error(String)
    }

    var body: some View {
        VStack(spacing: 24) {
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .symbolRenderingMode(.hierarchical)
                }
                .accessibilityLabel("Close")
                .help("Close")
            }

            Spacer()

            Image(systemName: "star.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(Color.coral)

            Text("Unlock FormationFlow Pro")
                .font(.title2.bold())

            VStack(alignment: .leading, spacing: 12) {
                featureRow("Unlimited formations")
                featureRow("Athlete roles & colors")
                featureRow("Timing controls")
                featureRow("Advanced path waypoints")
                featureRow("Sketch paths by drawing")
                featureRow("Multiple routines")
                featureRow("PDF playbook export")
                featureRow("Paste & reuse team rosters")
            }
            .padding(.horizontal, 32)

            Spacer()

            if case .pending = purchaseState {
                Label("Waiting for approval", systemImage: "clock")
                    .foregroundColor(.secondary)
                    .padding(.vertical, 14)
            } else {
                if case .error(let message) = purchaseState {
                    Text(message)
                        .foregroundColor(.red)
                        .font(.caption)
                }

                Button {
                    Task { await handlePurchase() }
                } label: {
                    purchaseButtonLabel
                }
                .buttonStyle(.borderedProminent)
                .tint(.coral)
                .disabled(isPurchaseLoading)
                .accessibilityLabel(purchaseAccessibilityLabel)
                .accessibilityHint(purchaseAccessibilityHint)
                .help(purchaseHelpText)
            }

            Button {
                Task {
                    isRestoring = true
                    let outcome = await entitlementManager.restore()
                    isRestoring = false
                    if entitlementManager.isPro {
                        dismiss()
                    } else if case .unknown = outcome {
                        // Don't claim they never bought it when we simply couldn't ask.
                        restoreAlertMessage = "Couldn't reach the App Store. Check your connection and try again."
                    } else {
                        restoreAlertMessage = "No prior purchases were found on this Apple ID."
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    if isRestoring {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle())
                    }
                    Text(isRestoring ? "Restoring Purchase..." : "Restore Purchase")
                }
            }
            .font(.footnote)
            .foregroundColor(.secondary)
            .disabled({
                if case .loading = purchaseState { return true }
                return isRestoring
            }())
            .accessibilityLabel(isRestoring ? "Restoring Purchase" : "Restore Purchase")
            .accessibilityHint(isRestoring ? "Currently restoring previous purchases" : "Restore previous purchases")
            .help(isRestoring ? "Restoring Purchase" : "Restore Purchase")

            Text("One-time purchase. No subscription.")
                .font(.caption)
                .foregroundColor(.secondary)

            // DEBUG UNLOCK
            #if DEBUG
            Button("DEBUG: FORCE UNLOCK PRO") {
                Task {
                    await entitlementManager.debugForceProStatus()
                }
            }
            .font(.caption.bold())
            .foregroundColor(.green)
            .padding(.top, 4)
            
            Button("DEBUG: RESET PRO (Test Purchase)") {
                Task {
                    await entitlementManager.debugResetProStatus()
                }
            }
            .font(.caption.bold())
            .foregroundColor(.red)
            .padding(.top, 2)
            #endif

            Spacer()
        }
        .padding()
        .onChange(of: entitlementManager.isPro) { _, isPro in
            logger.info("isPro changed to: \(isPro)")
            if isPro { dismiss() }
        }
        .onAppear {
            logger.info("📱 ProUpgradeSheet appeared. isPro = \(entitlementManager.isPro)")
            if entitlementManager.isPro { dismiss() }
        }
        .onDisappear {
            logger.info("👋 ProUpgradeSheet disappeared")
        }
        .alert(
            "Restore Purchases",
            isPresented: Binding(
                get: { restoreAlertMessage != nil },
                set: { if !$0 { restoreAlertMessage = nil } }
            ),
            presenting: restoreAlertMessage
        ) { _ in
            Button("OK", role: .cancel) { restoreAlertMessage = nil }
        } message: { message in
            Text(message)
        }
        .task {
            do {
                let products = try await Product.products(for: [EntitlementManager.productID])
                product = products.first
            } catch {
                logger.error("Failed to load product: \(error.localizedDescription, privacy: .private)")
            }
        }
    }

    private var purchaseButtonLabel: some View {
        let priceSuffix = product.map { " — \($0.displayPrice)" } ?? ""
        let buttonText = purchaseButtonText(priceSuffix: priceSuffix)
        
        return HStack(spacing: 8) {
            if case .loading = purchaseState {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
            }
            Text(buttonText)
                .font(.headline)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
    }

    private var isPurchaseLoading: Bool {
        if case .loading = purchaseState { return true }
        return false
    }

    private var purchaseAccessibilityLabel: String {
        if case .loading = purchaseState { return "Upgrading" }
        if case .error(_) = purchaseState { return "Try Again" }
        return "Upgrade"
    }

    private var purchaseAccessibilityHint: String {
        if case .loading = purchaseState { return "Upgrading to Pro version" }
        if case .error(_) = purchaseState { return "Try upgrading to Pro version again" }
        return "Upgrade to Pro version"
    }

    private var purchaseHelpText: String {
        if case .loading = purchaseState { return "Upgrading" }
        if case .error(_) = purchaseState { return "Try Again" }
        return "Upgrade"
    }
    
    private func purchaseButtonText(priceSuffix: String) -> String {
        if case .loading = purchaseState {
            return "Upgrading..."
        }
        if case .error(_) = purchaseState {
            return "Try Again\(priceSuffix)"
        }
        return "Upgrade\(priceSuffix)"
    }
    
    private func featureRow(_ text: String) -> some View {
        Label(text, systemImage: "checkmark.circle.fill")
            .foregroundColor(.primary)
    }

    private func handlePurchase() async {
        logger.info("🛒 User tapped Upgrade button")
        purchaseState = .loading
        do {
            logger.info("💳 Calling entitlementManager.purchase()...")
            let result = try await entitlementManager.purchase()
            logger.info("✅ Purchase call returned")
            switch result {
            case .success:
                logger.info("🎉 Purchase succeeded")
                purchaseState = .idle
            case .userCancelled:
                logger.info("❌ Purchase cancelled by user")
                purchaseState = .idle
            case .pending:
                logger.info("⏳ Purchase pending")
                purchaseState = .pending
            case .failed:
                logger.error("❌ Purchase failed")
                purchaseState = .error("Purchase could not be completed.")
            }
        } catch {
            logger.error("💥 Purchase threw error: \(error.localizedDescription, privacy: .private)")
            // The user may already own Pro (e.g. "You've already downloaded this" when
            // re-buying an owned non-consumable). Attempt a restore/sync before erroring —
            // if they own it, this unlocks silently and the sheet dismisses via isPro.
            await entitlementManager.restore()
            if entitlementManager.isPro {
                logger.info("Recovered via restore after purchase error")
                purchaseState = .idle
                return
            }
            let message = (error as? LocalizedError)?.errorDescription
                ?? "Something went wrong. Please try again."
            purchaseState = .error(message)
        }
    }
}


// MARK: - More Coaching Apps (cross-promotion)

/// One of Ian's other App Store apps, surfaced from the workspace overflow menus.
/// Keep this list in sync with the developer page (apps.apple.com/developer/id1864051409).
struct CoachingApp: Identifiable {
    let id: String          // App Store numeric ID
    let name: String
    let tagline: String
    /// Asset catalog image of the live App Store icon.
    let iconAsset: String
    let price: String

    /// Product page on the App Store. No country code, so the device storefront is used.
    var storeURL: URL { URL(string: "https://apps.apple.com/app/id\(id)")! }

    static let others: [CoachingApp] = [
        CoachingApp(id: "6823235453", name: "StuntScope",
                    tagline: "Record a stunt or tumbling pass. The replay opens the moment you stop.",
                    iconAsset: "CoachingAppStuntScope", price: StuntScopeFreePromo.isActive ? "Free right now" : "Free"),
        CoachingApp(id: "6777192892", name: "HitRate: Skill Tracker",
                    tagline: "Count every hit, bobble and fall. Hit % per skill, per group, over the season. Apple Watch included.",
                    iconAsset: "CoachingAppHitRate", price: "$2.99"),
        CoachingApp(id: "6760259826", name: "CoachCard",
                    tagline: "Silent coaching whiteboard for iPad. Flash scores and cues across a loud gym.",
                    iconAsset: "CoachingAppCoachCard", price: "$4.99"),
        CoachingApp(id: "6766343275", name: "PracticeMix",
                    tagline: "Turn your competition mix into timed practice blocks with reps and rest.",
                    iconAsset: "CoachingAppPracticeMix", price: "$7.99"),
        CoachingApp(id: "6763985604", name: "Vid-e-Note",
                    tagline: "Draw on any video with Apple Pencil. Mark up stunts and tumbling frame by frame.",
                    iconAsset: "CoachingAppVidENote", price: "$4.99")
    ]
}

/// The StuntScope "free right now" promo. Its last day is 31 December 2026 on the device's clock;
/// from 1 January 2027 the announcement stops showing by itself, so a build that is never updated
/// does not keep saying it after the subscription starts.
enum StuntScopeFreePromo {
    static let end = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: .current,
                                    year: 2027, month: 1, day: 1).date ?? .distantPast
    static var isActive: Bool { Date() < end }
}

/// Pinned on the routine list until dismissed, so people who already have
/// FormationFlow see it without opening More Coaching Tools. StuntScope 1.0 is
/// free on the App Store for a limited time; a subscription is planned later.
struct StuntScopePromoBanner: View {
    @AppStorage("dismissedStuntScopeFreePromo") private var dismissed = false
    @Environment(\.openURL) private var openURL

    private static let storeURL = URL(string: "https://apps.apple.com/app/id6823235453")!

    var body: some View {
        if !dismissed && StuntScopeFreePromo.isActive {
            HStack(alignment: .center, spacing: 8) {
                Button {
                    openURL(Self.storeURL)
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        Image("CoachingAppStuntScope")
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("StuntScope")
                                .font(.subheadline.weight(.semibold))
                            Text("Free right now")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.coral)
                            Text("Record a stunt or tumbling pass. The replay opens the moment you stop.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("StuntScope, free right now. Opens the App Store.")

                Button {
                    dismissed = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss StuntScope announcement")
            }
            .padding(12)
            .background(Color.coral.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.coral.opacity(0.35), lineWidth: 1)
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }
}

/// Sheet listing the rest of the coaching toolkit. Every row opens the App Store.
struct MoreCoachingAppsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(CoachingApp.others) { app in
                        Button {
                            openURL(app.storeURL)
                        } label: {
                            HStack(alignment: .top, spacing: 14) {
                                Image(app.iconAsset)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(app.name).font(.headline)
                                        Spacer()
                                        Text(app.price).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    }
                                    Text(app.tagline).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(app.name), \(app.price). Opens the App Store.")
                    }
                } header: {
                    Text("From the same coach")
                } footer: {
                    Text("Built for real practices. Every app works offline with no account.")
                }
            }
            .navigationTitle("More Coaching Tools")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
