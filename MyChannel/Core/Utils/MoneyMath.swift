//
//  MoneyMath.swift
//  MyChannel
//
//  Pure, testable money arithmetic. Currency is handled in INTEGER CENTS to avoid
//  floating-point rounding errors (per money-and-compliance rules). The only place
//  dollars→cents conversion happens should be through `cents(fromDollars:)`, which
//  rounds rather than truncates — `Int(19.99 * 100)` is 1998, not 1999.
//
//  Firestore contract (canonical):
//  - Prefer `amountCents` / `platformFeeCents` / `netAmountCents` (Int) on money docs.
//  - Dollar Doubles may remain for display/legacy reads; never use them for settlement.
//  - Server escrow Cloud Functions are authoritative for captures/transfers.
//

import Foundation

enum MoneyMath {
    /// Platform fee on VS Matches (10%).
    static let platformFeePercent: Double = 0.10

    /// Convert a dollar amount to integer cents, rounding to the nearest cent.
    /// Rounding (not truncation) prevents undercharging by a penny on values
    /// like 19.99 that aren't exactly representable in binary floating point.
    static func cents(fromDollars dollars: Double) -> Int {
        Int((dollars * 100).rounded())
    }

    /// Convert integer cents back to dollars.
    static func dollars(fromCents cents: Int) -> Double {
        Double(cents) / 100.0
    }

    /// Creator keeps 90% of revenue MyChannel controls. The platform keeps 10%.
    static let creatorSharePercent: Double = 1 - platformFeePercent

    /// Apple's App Store fee on in-app purchases. MyChannel does not keep this.
    static let appleFeePercent: Double = 0.30

    /// Creator share of an Apple purchase: 90% of the amount Apple pays MyChannel.
    /// Apple keeps 30% of the sticker price, then the creator keeps 90% of the rest.
    static func creatorShareAfterAppleCents(grossCents: Int) -> Int {
        appleSettlement(grossCents: grossCents).creatorCents
    }

    /// Platform fee in cents for a gross amount in cents, rounded to the nearest cent.
    static func platformFeeCents(grossCents: Int, feePercent: Double = platformFeePercent) -> Int {
        Int((Double(grossCents) * feePercent).rounded())
    }

    /// Creator share in cents. Uses the same rounding as the platform fee so the two parts add up to the gross.
    static func creatorShareCents(grossCents: Int, feePercent: Double = platformFeePercent) -> Int {
        max(0, grossCents - platformFeeCents(grossCents: grossCents, feePercent: feePercent))
    }

    struct Settlement: Equatable {
        let appleCents: Int
        let platformCents: Int
        let creatorCents: Int
    }

    /// Ads and other money MyChannel collects directly.
    static func directSettlement(grossCents: Int) -> Settlement {
        let platform = platformFeeCents(grossCents: grossCents)
        return Settlement(appleCents: 0, platformCents: platform, creatorCents: max(0, grossCents - platform))
    }

    /// Tips, Super Thanks, memberships, gifts, and stickers bought through the App Store.
    static func appleSettlement(grossCents: Int) -> Settlement {
        let apple = platformFeeCents(grossCents: grossCents, feePercent: appleFeePercent)
        let paidToApp = max(0, grossCents - apple)
        let creator = creatorShareCents(grossCents: paidToApp)
        return Settlement(appleCents: apple, platformCents: max(0, paidToApp - creator), creatorCents: creator)
    }

    /// Winner payout in cents: gross minus platform fee. Always non-negative.
    static func winnerPayoutCents(grossCents: Int, feePercent: Double = platformFeePercent) -> Int {
        max(0, grossCents - platformFeeCents(grossCents: grossCents, feePercent: feePercent))
    }

    /// Splits a gross escrow amount into refund vs retained portions (both in cents).
    /// `requestedRefundCents` is clamped to `[0, grossCents]` so retained is never negative.
    static func partialRefundCents(grossCents: Int, requestedRefundCents: Int) -> (refund: Int, retained: Int) {
        let refund = max(0, min(requestedRefundCents, grossCents))
        return (refund: refund, retained: grossCents - refund)
    }

    /// Super Thanks goes through Apple. The creator keeps 90% of what Apple pays MyChannel.
    static let superThanksPlatformFeePercent: Double = platformFeePercent

    /// Creator share of a Super Thanks purchase in cents, after Apple's fee and the 10% platform fee.
    static func superThanksCreatorShareCents(grossCents: Int) -> Int {
        creatorShareAfterAppleCents(grossCents: grossCents)
    }

    /// Revenue per single impression in cents from a CPM quoted in dollars (e.g. $12.50 → 1.25¢).
    static func impressionCents(fromCPM cpmDollars: Double) -> Int {
        Int((cpmDollars / 1000.0 * 100).rounded())
    }
}
