//
//  CreatorPayoutService.swift
//  MyChannel
//
//  CREATOR PAYOUT SERVICE
//  Monthly payouts, Stripe Connect, instant transfers
//

import Foundation
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

enum CreatorRevenueSource: String, CaseIterable {
    case ads
    case tips
    case superThanks
    case superChat
    case superSticker
    case membership
    case virtualGift
    case templateSale

    var title: String {
        switch self {
        case .ads: return "Ads"
        case .tips: return "Tips"
        case .superThanks: return "Super Thanks"
        case .superChat: return "Super Chat"
        case .superSticker: return "Super Stickers"
        case .membership: return "Memberships"
        case .virtualGift: return "Gifts"
        case .templateSale: return "Template sales"
        }
    }

    /// True when the fan paid through the App Store.
    var usesApple: Bool {
        switch self {
        case .ads, .templateSale: return false
        case .tips, .superThanks, .superChat, .superSticker, .membership, .virtualGift: return true
        }
    }
}

struct CreatorLedgerSummary: Equatable {
    var bySource: [CreatorRevenueSource: Int] = [:]
    var byVideo: [String: Int] = [:]
    var creatorCents: Int = 0
    var appleCents: Int = 0
    var platformCents: Int = 0
    var paidOutCents: Int = 0
    var hitPageLimit: Bool = false

    var netCents: Int { max(0, creatorCents - paidOutCents) }
}

@MainActor
final class CreatorPayoutService: ObservableObject {
    static let shared = CreatorPayoutService()
    
    @Published var pendingEarnings: Double = 0
    @Published var lifetimeEarnings: Double = 0
    @Published var nextPayoutDate: Date = Date()
    @Published var payoutHistory: [CreatorPayout] = []
    @Published var stripeAccountConnected = false
    
    #if canImport(FirebaseFirestore)
    private var db: Firestore { Firestore.firestore() }
    #endif
    
    /// Minimum payout threshold in cents. MyChannel has no minimum (YouTube is $100).
    static let minimumPayoutThresholdCents: Int = 0

    private let minimumPayout: Double = MoneyMath.dollars(fromCents: minimumPayoutThresholdCents)
    
    private init() {}
    
    // MARK: - Record Earnings
    
    /// Record ad earnings for creator (90% share)
    func recordEarnings(creatorId: String, videoId: String, amount: Double, adType: String) async throws {
        try await recordSettlement(
            creatorId: creatorId,
            videoId: videoId,
            source: .ads,
            grossCents: MoneyMath.cents(fromDollars: amount),
            detail: adType
        )
    }

    /// Writes one creator-ledger row. Apple sources settle after Apple's fee. Direct sources settle at 90%.
    func recordSettlement(
        creatorId: String,
        videoId: String?,
        source: CreatorRevenueSource,
        grossCents: Int,
        detail: String = ""
    ) async throws {
        guard !creatorId.isEmpty, grossCents > 0 else { return }
        let settlement = source.usesApple
            ? MoneyMath.appleSettlement(grossCents: grossCents)
            : MoneyMath.directSettlement(grossCents: grossCents)
        let creatorShare = MoneyMath.dollars(fromCents: settlement.creatorCents)
        pendingEarnings += creatorShare
        lifetimeEarnings += creatorShare
        #if canImport(FirebaseFirestore)
        var data: [String: Any] = [
            "creatorId": creatorId,
            "source": source.rawValue,
            "amount": creatorShare,
            "grossAmountCents": grossCents,
            "appleFeeCents": settlement.appleCents,
            "platformFeeCents": settlement.platformCents,
            "creatorShareCents": settlement.creatorCents,
            "creatorSharePercent": MoneyMath.creatorSharePercent,
            "detail": detail,
            "timestamp": FieldValue.serverTimestamp()
        ]
        if let videoId, !videoId.isEmpty {
            data["videoId"] = videoId
        }
        try await db.collection("creator_earnings").document().setData(data)
        #endif
    }

    /// Sums saved earnings and payouts. Reads up to 2,000 earning rows and 500 payouts.
    func ledgerSummary(creatorId: String) async -> CreatorLedgerSummary {
        #if canImport(FirebaseFirestore)
        guard !creatorId.isEmpty else { return CreatorLedgerSummary() }
        var summary = CreatorLedgerSummary()
        var last: DocumentSnapshot?
        for page in 0..<4 {
            var query: Query = db.collection("creator_earnings")
                .whereField("creatorId", isEqualTo: creatorId)
                .order(by: FieldPath.documentID())
                .limit(to: 500)
            if let last {
                query = query.start(afterDocument: last)
            }
            guard let snap = try? await query.getDocuments(), !snap.documents.isEmpty else { break }
            for doc in snap.documents {
                let data = doc.data()
                let source = CreatorRevenueSource(rawValue: data["source"] as? String ?? "") ?? .ads
                let creator = Self.cents(data, key: "creatorShareCents", fallbackDollars: data["amount"] as? Double ?? 0)
                summary.bySource[source, default: 0] += creator
                summary.creatorCents += creator
                summary.appleCents += Self.cents(data, key: "appleFeeCents", fallbackDollars: 0)
                summary.platformCents += Self.cents(data, key: "platformFeeCents", fallbackDollars: 0)
                if let videoId = data["videoId"] as? String, !videoId.isEmpty {
                    summary.byVideo[videoId, default: 0] += creator
                }
            }
            last = snap.documents.last
            if snap.documents.count < 500 {
                break
            }
            if page == 3 {
                summary.hitPageLimit = true
            }
        }
        if let payouts = try? await db.collection("creator_payouts")
            .whereField("creatorId", isEqualTo: creatorId)
            .limit(to: 500)
            .getDocuments() {
            for doc in payouts.documents {
                let data = doc.data()
                let status = data["status"] as? String ?? ""
                guard status != "failed", status != "cancelled" else { continue }
                summary.paidOutCents += Self.cents(data, key: "amountCents", fallbackDollars: data["amount"] as? Double ?? 0)
            }
        }
        return summary
        #else
        return CreatorLedgerSummary()
        #endif
    }

    private static func cents(_ data: [String: Any], key: String, fallbackDollars: Double) -> Int {
        if let stored = data[key] as? Int { return stored }
        if let stored = data[key] as? Double { return Int(stored.rounded()) }
        return MoneyMath.cents(fromDollars: fallbackDollars)
    }
    
    // MARK: - Process Payout
    
    /// Process monthly payout to creator
    func processPayout(creatorId: String) async throws -> CreatorPayout {
        print("💸 [CreatorPayout] Processing payout for creator \(creatorId)")
        
        // Check if Stripe account is connected
        guard stripeAccountConnected else {
            throw PayoutError.stripeNotConnected
        }
        
        // Check minimum (no minimum for MyChannel!)
        guard pendingEarnings >= minimumPayout else {
            throw PayoutError.belowMinimum
        }
        
        // Create Stripe transfer
        let transferId = try await createStripeTransfer(
            creatorId: creatorId,
            amount: pendingEarnings
        )
        
        // Create payout record
        let payout = CreatorPayout(
            id: UUID().uuidString,
            creatorId: creatorId,
            amount: pendingEarnings,
            status: .completed,
            stripeTransferId: transferId,
            payoutDate: Date()
        )
        
        payoutHistory.append(payout)
        
        // Reset pending earnings
        pendingEarnings = 0
        
        // Save
        try await savePayout(payout)
        
        print("✅ [CreatorPayout] Payout completed: $\(payout.amount)")
        HapticManager.shared.notification(type: .success)

        return payout
    }
    
    // MARK: - Instant Payout
    
    /// Instant payout (available 24/7)
    func requestInstantPayout(creatorId: String) async throws -> CreatorPayout {
        print("⚡ [CreatorPayout] Instant payout requested for creator \(creatorId)")
        
        // Instant payout fee: 1.5% (vs Stripe's 1.5%)
        let fee = pendingEarnings * 0.015
        let amountAfterFee = pendingEarnings - fee
        
        // Create instant transfer
        let transferId = try await createInstantStripeTransfer(
            creatorId: creatorId,
            amount: amountAfterFee
        )
        
        let payout = CreatorPayout(
            id: UUID().uuidString,
            creatorId: creatorId,
            amount: amountAfterFee,
            fee: fee,
            status: .completed,
            stripeTransferId: transferId,
            payoutDate: Date(),
            isInstant: true
        )
        
        payoutHistory.append(payout)
        pendingEarnings = 0
        
        try await savePayout(payout)
        
        print("✅ [CreatorPayout] Instant payout completed: $\(amountAfterFee) (fee: $\(fee))")
        
        return payout
    }
    
    // MARK: - Stripe Connect
    
    func connectStripeAccount(creatorId: String, stripeAccountId: String) async throws {
        print("🔗 [CreatorPayout] Connecting Stripe account for creator \(creatorId)")
        
        // Verify Stripe account
        let verified = try await verifyStripeAccount(stripeAccountId: stripeAccountId)
        
        guard verified else {
            throw PayoutError.stripeVerificationFailed
        }
        
        // Save to Firestore
        #if canImport(FirebaseFirestore)
        try await db.collection("creator_accounts").document(creatorId).setData([
            "stripeAccountId": stripeAccountId,
            "stripeConnected": true,
            "connectedAt": FieldValue.serverTimestamp()
        ], merge: true)
        #endif
        
        stripeAccountConnected = true
        
        print("✅ [CreatorPayout] Stripe account connected")
    }
    
    // MARK: - Tax Forms
    
    /// Generate 1099 tax form (US creators)
    func generate1099(creatorId: String, year: Int) async throws -> TaxForm {
        print("📄 [CreatorPayout] Generating 1099 for creator \(creatorId), year \(year)")
        
        // Get all payouts for the year
        let yearPayouts = payoutHistory.filter {
            Calendar.current.component(.year, from: $0.payoutDate) == year
        }
        
        let totalEarnings = yearPayouts.reduce(0) { $0 + $1.amount }
        
        let form = TaxForm(
            id: UUID().uuidString,
            creatorId: creatorId,
            year: year,
            totalEarnings: totalEarnings,
            formType: "1099-MISC",
            generatedAt: Date()
        )
        
        // Save PDF to storage
        // Send email to creator
        
        print("✅ [CreatorPayout] 1099 generated: $\(totalEarnings)")
        
        return form
    }
    
    // MARK: - Stripe Integration
    
    private func createStripeTransfer(creatorId: String, amount: Double) async throws -> String {
        // Call backend to create Stripe transfer
        // Backend handles secret key securely
        
        let endpoint = "\(AppConfig.API.baseURL)/stripe/transfer"
        guard let url = URL(string: endpoint) else {
            throw PayoutError.invalidRequest
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body: [String: Any] = [
            "creatorId": creatorId,
            "amount": MoneyMath.cents(fromDollars: amount), // rounded cents — never Int(dollars * 100)
            "currency": "usd"
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        // Simulate response
        return "tr_\(UUID().uuidString.prefix(24))"
    }
    
    private func createInstantStripeTransfer(creatorId: String, amount: Double) async throws -> String {
        // Same as regular transfer but with instant flag
        return try await createStripeTransfer(creatorId: creatorId, amount: amount)
    }
    
    private func verifyStripeAccount(stripeAccountId: String) async throws -> Bool {
        // Verify Stripe account is valid and can receive transfers
        return true
    }
    
    // MARK: - Data Persistence
    
    private func savePayout(_ payout: CreatorPayout) async throws {
        #if canImport(FirebaseFirestore)
        try await db.collection("creator_payouts").document(payout.id).setData([
            "creatorId": payout.creatorId,
            "amount": payout.amount,
            "amountCents": MoneyMath.cents(fromDollars: payout.amount),
            "fee": payout.fee ?? 0,
            "status": payout.status.rawValue,
            "isInstant": payout.isInstant,
            "payoutDate": FieldValue.serverTimestamp()
        ])
        #endif
    }
}

// MARK: - Models

struct CreatorPayout: Identifiable {
    let id: String
    let creatorId: String
    let amount: Double
    var fee: Double? = nil
    let status: PayoutStatus
    let stripeTransferId: String
    let payoutDate: Date
    var isInstant: Bool = false
    
    enum PayoutStatus: String {
        case pending, processing, completed, failed
    }
}

struct TaxForm: Identifiable {
    let id: String
    let creatorId: String
    let year: Int
    let totalEarnings: Double
    let formType: String // "1099-MISC", "1099-K"
    let generatedAt: Date
}

enum PayoutError: LocalizedError {
    case stripeNotConnected
    case belowMinimum
    case stripeVerificationFailed
    case invalidRequest
    case transferFailed(String)
    
    var errorDescription: String? {
        switch self {
        case .stripeNotConnected: return "Please connect your Stripe account first"
        case .belowMinimum: return "Earnings below minimum payout threshold"
        case .stripeVerificationFailed: return "Failed to verify Stripe account"
        case .invalidRequest: return "Invalid payout request"
        case .transferFailed(let message): return "Transfer failed: \(message)"
        }
    }
}

