//
//  MyChannelPlusView.swift
//  MyChannel
//
//  🌟 MYCHANNEL PLUS+ PREMIUM SUBSCRIPTION
//  Sleek, modern, clean design - NO gradients!
//  Full parity with YouTube Premium features
//

import SwiftUI
import StoreKit

struct MyChannelPlusView: View {
    @StateObject private var storeKit = StoreKitService.shared
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPlan: SubscriptionPlan = .monthly
    @State private var showingPurchaseSuccess = false
    @State private var showingError = false
    @State private var errorMessage = ""
    @State private var isPurchasing = false
    @State private var showingTerms = false
    @State private var showingPrivacy = false
    
    var body: some View {
        ZStack {
            // Clean white/dark background
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()
            
            if !AppConfig.Features.enableSubscriptions {
                // 🔥 FIX 2.1(b): Show Coming Soon when IAPs not yet submitted
                comingSoonView
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // Header
                        header
                        
                        // Benefits Grid
                        benefitsGrid
                            .padding(.top, 40)
                        
                        // Pricing Plans
                        pricingPlans
                            .padding(.top, 50)
                        
                        // Subscribe Button
                        subscribeButton
                            .padding(.top, 30)
                        
                        // Features Comparison
                        featuresComparison
                            .padding(.top, 50)
                        
                        // Footer
                        footer
                            .padding(.top, 40)
                            .padding(.bottom, 100)
                    }
                    .padding(.horizontal, 20)
                }
            }
            
            // Close Button
            VStack {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.secondary)
                            .frame(width: 32, height: 32)
                            .background(Color(uiColor: .secondarySystemBackground))
                            .clipShape(Circle())
                    }
                    .padding(.trailing, 20)
                    .padding(.top, 50)
                }
                Spacer()
            }
        }
        .alert("Subscription Active!", isPresented: $showingPurchaseSuccess) {
            Button("Let's Go!") {
                dismiss()
            }
        } message: {
            Text("Welcome to MyChannel Plus+! Enjoy ad-free videos and offline downloads.")
        }
        .alert("Error", isPresented: $showingError) {
            Button("OK") {}
        } message: {
            Text(errorMessage)
        }
        .sheet(isPresented: $showingTerms) {
            NavigationStack {
                TermsView()
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("Done") { showingTerms = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showingPrivacy) {
            NavigationStack {
                PrivacyPolicyView()
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("Done") { showingPrivacy = false }
                        }
                    }
            }
        }
        .task {
            guard AppConfig.Features.enableSubscriptions else { return }
            // Pre-load products so purchase button works immediately
            if storeKit.products.isEmpty {
                await storeKit.loadProducts()
            }
        }
    }
    
    // MARK: - Coming Soon (when IAPs are not yet submitted)
    
    private var comingSoonView: some View {
        VStack(spacing: 24) {
            Spacer()
            
            ZStack {
                Circle()
                    .fill(Color.black)
                    .frame(width: 80, height: 80)
                
                Image(systemName: "plus")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundColor(.white)
            }
            
            Text("Unavailable")
                .font(.system(size: 28, weight: .bold))
                .foregroundColor(.primary)
            
            Text("Coming Soon")
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(.secondary)
            
            Text("This section is not available in the current build.")
                .font(.system(size: 16))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            
            Spacer()
            
            Button {
                dismiss()
            } label: {
                Text("Got it")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(Color.black)
                    .cornerRadius(28)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
    }
    
    // MARK: - Header
    
    private var header: some View {
        VStack(spacing: 12) {
            // Plus+ Logo
            ZStack {
                Circle()
                    .fill(Color.black)
                    .frame(width: 80, height: 80)
                
                Image(systemName: "plus")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundColor(.white)
            }
            .padding(.top, 80)
            
            // Title
            Text("MyChannel")
                .font(.system(size: 28, weight: .bold))
                .foregroundColor(.primary)
            
            Text("Plus+")
                .font(.system(size: 28, weight: .bold))
                .foregroundColor(.black)
            
            // Subtitle
            Text("Ad-free videos, offline downloads, and more")
                .font(.system(size: 16, weight: .regular))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
        }
    }
    
    // MARK: - Benefits Grid
    
    private var benefitsGrid: some View {
        VStack(spacing: 20) {
            HStack(spacing: 15) {
                benefitCard(
                    icon: "play.slash.fill",
                    title: "Ad-Free",
                    description: "Watch videos without interruptions"
                )
                
                benefitCard(
                    icon: "arrow.down.circle.fill",
                    title: "Downloads",
                    description: "Save videos for offline viewing"
                )
            }
            
            HStack(spacing: 15) {
                benefitCard(
                    icon: "play.fill",
                    title: "Background Play",
                    description: "Listen with screen off or minimized"
                )
                
                benefitCard(
                    icon: "star.fill",
                    title: "Early Access",
                    description: "Try new features before everyone"
                )
            }
        }
    }
    
    private func benefitCard(icon: String, title: String, description: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 28))
                .foregroundColor(.black)
            
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.primary)
            
            Text(description)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color(uiColor: .secondarySystemBackground))
        .cornerRadius(16)
    }
    
    // MARK: - Pricing Plans

    /// Live App Store price. Purchase stays disabled until this product has loaded.
    private func storeProduct(for plan: SubscriptionPlan) -> Product? {
        storeKit.products.first { $0.id == plan.productID }
    }

    private var plansReady: Bool {
        storeProduct(for: .monthly) != nil && storeProduct(for: .annual) != nil
    }

    private func priceString(for plan: SubscriptionPlan) -> String {
        storeProduct(for: plan)?.displayPrice ?? ""
    }

    /// Savings vs paying monthly for a year, from the prices StoreKit returned.
    private var annualSavingsText: String? {
        guard let monthly = storeProduct(for: .monthly),
              let annual = storeProduct(for: .annual),
              monthly.price > 0 else { return nil }
        let yearlyAtMonthly = monthly.price * 12
        guard yearlyAtMonthly > annual.price else { return nil }
        let percent = NSDecimalNumber(decimal: (yearlyAtMonthly - annual.price) / yearlyAtMonthly * 100).intValue
        guard percent > 0 else { return nil }
        return "Save \(percent)%"
    }

    private var pricingPlans: some View {
        VStack(spacing: 12) {
            Text("Choose your plan")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(.primary)

            if !plansReady {
                planUnavailableState
            }

            if plansReady {
            VStack(spacing: 12) {
                // Monthly Plan
                PlanCard(
                    plan: .monthly,
                    isSelected: selectedPlan == .monthly,
                    price: priceString(for: .monthly),
                    period: "month",
                    savings: nil
                ) {
                    selectedPlan = .monthly
                }
                
                // Annual Plan
                PlanCard(
                    plan: .annual,
                    isSelected: selectedPlan == .annual,
                    price: priceString(for: .annual),
                    period: "year",
                    savings: annualSavingsText
                ) {
                    selectedPlan = .annual
                }
            }
            .padding(.top, 20)
            }
        }
    }

    private var planUnavailableState: some View {
        VStack(spacing: 12) {
            if storeKit.isLoading {
                ProgressView("Loading plans from the App Store")
                    .font(.system(size: 15))
                    .padding(.top, 24)
            } else {
                Text("Subscriptions are temporarily unavailable.")
                    .font(.system(size: 15, weight: .semibold))
                    .multilineTextAlignment(.center)
                Text("The App Store did not return MyChannel Plus prices. You can try again in a moment.")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                Button("Try Again") {
                    HapticManager.shared.impact(style: .light)
                    Task { await storeKit.loadProducts() }
                }
                .font(.system(size: 15, weight: .semibold))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .accessibilityElement(children: .combine)
    }
    
    // MARK: - Subscribe Button
    
    private var subscribeButton: some View {
        VStack(spacing: 12) {
            if plansReady {
            Button {
                subscribeToPlan()
            } label: {
                HStack(spacing: 10) {
                    if isPurchasing {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Text("Start Free Trial")
                            .font(.system(size: 18, weight: .bold))
                    }
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(Color.black)
                .cornerRadius(28)
            }
            .disabled(isPurchasing || storeProduct(for: selectedPlan) == nil)
            .accessibilityLabel(isPurchasing ? "Processing subscription" : "Start MyChannel Plus free trial")
            .accessibilityHint("Opens the App Store purchase sheet for the selected plan")
            }

            if plansReady {
            // 3.1.2(c): Must show title, length, and price on the purchase screen itself.
            VStack(spacing: 4) {
                Text("MyChannel Plus+ · \(selectedPlan == .monthly ? "Monthly" : "Annual") · \(priceString(for: selectedPlan))/\(selectedPlan == .monthly ? "mo" : "yr")")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)
                    .contentTransition(.numericText())

                Text("7-day free trial · renews automatically · cancel anytime")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            }
        }
    }
    
    // MARK: - Features Comparison
    
    private var featuresComparison: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("All MyChannel Plus+ Features")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(.primary)
            
            VStack(spacing: 0) {
                featureRow(icon: "play.slash.fill", title: "Ad-free videos", description: "No ads before, during, or after videos")
                Divider().padding(.leading, 50)
                
                featureRow(icon: "arrow.down.circle.fill", title: "Offline downloads", description: "Download videos to watch anywhere")
                Divider().padding(.leading, 50)
                
                featureRow(icon: "play.fill", title: "Background play", description: "Keep videos playing when you switch apps")
                Divider().padding(.leading, 50)
                
                featureRow(icon: "pip.fill", title: "Picture-in-picture", description: "Watch videos while using other apps")
                Divider().padding(.leading, 50)
                
                featureRow(icon: "star.fill", title: "Early access features", description: "Try new features before everyone else")
                Divider().padding(.leading, 50)
                
                featureRow(icon: "crown.fill", title: "Premium badge", description: "Show your support with a Plus+ badge")
                Divider().padding(.leading, 50)
                
                featureRow(icon: "gauge.high", title: "Higher video quality", description: "Stream videos in best available quality")
                Divider().padding(.leading, 50)
                
                featureRow(icon: "bolt.fill", title: "Priority support", description: "Get help from our team faster")
            }
            .background(Color(uiColor: .secondarySystemBackground))
            .cornerRadius(16)
        }
    }
    
    private func featureRow(icon: String, title: String, description: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 22))
                .foregroundColor(.black)
                .frame(width: 28)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.primary)
                
                Text(description)
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }
    
    // MARK: - Footer
    
    private var footer: some View {
        VStack(spacing: 16) {
            // Restore Purchases (required by Apple)
            Button {
                Task {
                    isPurchasing = true
                    await storeKit.restore()
                    isPurchasing = false
                    if storeKit.isPremium {
                        showingPurchaseSuccess = true
                        HapticManager.shared.successPattern()
                    }
                }
            } label: {
                Text("Restore Purchases")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Color(uiColor: .secondarySystemBackground))
                    .cornerRadius(12)
            }
            
            // 3.1.2(c): Disclosure must name the subscription, length, price, and
            // link to both EULA and Privacy Policy. Price shown dynamically above.
            Text("Subscription renews automatically unless cancelled at least 24 hours before the end of the current period. Free trial available for new subscribers only — unused trial is forfeited on purchase. Manage or cancel in Settings › Apple Account › Subscriptions.")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10)

            // 3.1.2(c): Functional links to EULA and Privacy Policy are required.
            HStack(spacing: 24) {
                Button("Terms of Use (EULA)") {
                    showingTerms = true
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.primary)

                Button("Privacy Policy") {
                    showingPrivacy = true
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.primary)
            }
            .accessibilityElement(children: .contain)
        }
    }
    
    // MARK: - Actions
    
    private func subscribeToPlan() {
        guard storeProduct(for: selectedPlan) != nil else {
            errorMessage = "This plan isn't available from the App Store yet."
            showingError = true
            return
        }
        isPurchasing = true
        
        Task {
            do {
                let success = try await storeKit.purchase(plan: selectedPlan)
                await MainActor.run {
                    isPurchasing = false
                    if success {
                        showingPurchaseSuccess = true
                        HapticManager.shared.successPattern()
                    } else {
                        errorMessage = "Purchase was cancelled"
                        showingError = true
                    }
                }
            } catch {
                await MainActor.run {
                    isPurchasing = false
                    errorMessage = error.localizedDescription
                    showingError = true
                    HapticManager.shared.errorPattern()
                }
            }
        }
    }
}

// MARK: - Plan Card

struct PlanCard: View {
    let plan: SubscriptionPlan
    let isSelected: Bool
    let price: String
    let period: String
    let savings: String?
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 16) {
                // Radio Button
                ZStack {
                    Circle()
                        .stroke(isSelected ? Color.black : Color.secondary.opacity(0.3), lineWidth: 2)
                        .frame(width: 24, height: 24)
                    
                    if isSelected {
                        Circle()
                            .fill(Color.black)
                            .frame(width: 14, height: 14)
                    }
                }
                
                // Plan Info
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(plan.displayName)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.primary)
                        
                        if let savings = savings {
                            Text(savings)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.green)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.green.opacity(0.1))
                                .cornerRadius(4)
                        }
                    }
                    
                    Text(plan == .annual ? "Best value" : "Flexible option")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                // Price
                VStack(alignment: .trailing, spacing: 2) {
                    Text(price)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.primary)
                    
                    Text("per \(period)")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(uiColor: .secondarySystemBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(isSelected ? Color.black : Color.clear, lineWidth: 2)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Subscription Plan

enum SubscriptionPlan: String, CaseIterable {
    case monthly = "monthly"
    case annual = "annual"
    
    var displayName: String {
        switch self {
        case .monthly: return "Monthly"
        case .annual: return "Annual"
        }
    }
    
    var priceText: String {
        switch self {
        case .monthly: return "$4.99/month"
        case .annual: return "$49.99/year"
        }
    }
    
    var productID: String {
        switch self {
        case .monthly: return "com.mychannel.plus.monthly"
        case .annual: return "com.mychannel.plus.annual"
        }
    }
}

// MARK: - Preview

#Preview {
    MyChannelPlusView()
}

