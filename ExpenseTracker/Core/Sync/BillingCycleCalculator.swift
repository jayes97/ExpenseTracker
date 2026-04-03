import Foundation

/// Pure date-calculation logic for billing cycles. No side effects — easy to unit test.
struct BillingCycleCalculator {

    /// Calculates the start date for initial sync when a card is first added.
    ///
    /// - If today < billingDate → sync from PREVIOUS month's billingDate
    /// - If today >= billingDate → sync from CURRENT month's billingDate
    ///
    /// Handles edge cases: billing day 31 in a 28-day month is clamped to the month's last day.
    static func initialSyncStartDate(
        billingDate: Int,
        referenceDate: Date = Date()
    ) -> Date {
        let calendar = Calendar.current
        let today = calendar.component(.day, from: referenceDate)
        let clamped = clampBillingDate(billingDate, for: referenceDate)

        if today < clamped {
            // Card added BEFORE billing date → sync from previous month's billing date
            let previousMonth = calendar.date(byAdding: .month, value: -1, to: referenceDate)!
            return makeDateForBillingDay(billingDate, relativeTo: previousMonth)
        } else {
            // Card added ON or AFTER billing date → sync from current month's billing date
            return makeDateForBillingDay(billingDate, relativeTo: referenceDate)
        }
    }

    /// Returns the current billing cycle start for an active card.
    static func currentCycleStart(
        billingDate: Int,
        referenceDate: Date = Date()
    ) -> Date {
        return initialSyncStartDate(billingDate: billingDate, referenceDate: referenceDate)
    }

    /// Returns the current billing cycle end (the day before the next billing date).
    static func currentCycleEnd(
        billingDate: Int,
        referenceDate: Date = Date()
    ) -> Date {
        let cycleStart = currentCycleStart(billingDate: billingDate, referenceDate: referenceDate)
        let calendar = Calendar.current
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: cycleStart)!
        let nextCycleStart = makeDateForBillingDay(billingDate, relativeTo: nextMonth)
        // End of cycle = one second before next cycle start
        return calendar.date(byAdding: .second, value: -1, to: nextCycleStart)!
    }

    // MARK: - Private

    /// Clamps billing date to the last valid day of the given month.
    private static func clampBillingDate(_ day: Int, for date: Date) -> Int {
        let calendar = Calendar.current
        let range = calendar.range(of: .day, in: .month, for: date)!
        return min(day, range.upperBound - 1)
    }

    /// Creates a date at midnight on the billing day for the same month/year as `date`.
    private static func makeDateForBillingDay(_ day: Int, relativeTo date: Date) -> Date {
        let calendar = Calendar.current
        var comps = calendar.dateComponents([.year, .month], from: date)
        let range = calendar.range(of: .day, in: .month, for: date)!
        comps.day = min(day, range.upperBound - 1)
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        return calendar.date(from: comps)!
    }
}
