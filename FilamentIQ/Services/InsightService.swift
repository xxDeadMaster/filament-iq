import Foundation

/// Something worth knowing, found by comparing the user's own records. No AI is involved.
struct Insight: Identifiable, Equatable {
    enum Subject: Equatable {
        case failures, payments, project(UUID), customer(UUID), estimates
    }

    let subject: Subject
    let symbol: String
    let title: String
    let detail: String
    let tone: StatusBadge.Tone
    var id: String { "\(subject)" }
}

@MainActor
enum InsightService {
    /// The most useful first. Each one appears only when there is enough behind it.
    static func insights(_ report: AnalyticsReport, records: ReportRecords, currencyCode: String, now: Date = .now) -> [Insight] {
        func money(_ minor: Int) -> String { DisplayFormat.money(minor: minor, currencyCode: currencyCode) }
        func share(_ part: Int, of whole: Int) -> Decimal { whole > 0 ? Decimal(part) / Decimal(whole) : 0 }
        func percent(_ value: Decimal) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
        var found: [Insight] = []

        let waiting = records.quotes.filter { $0.status == .accepted && $0.currencyCode == currencyCode && $0.balanceMinor > 0 }
        if !waiting.isEmpty {
            found.append(Insight(
                subject: .payments, symbol: "hourglass",
                title: "\(money(waiting.reduce(0) { $0 + $1.balanceMinor })) is still to be paid",
                detail: "\(waiting.count) accepted \(waiting.count == 1 ? "quote has" : "quotes have") a balance, tax included.",
                tone: .warning
            ))
        }

        if let worst = report.projectProfit.last, worst.amountMinor < 0,
           records.projects.first(where: { $0.id == worst.id })?.status == .completed {
            found.append(Insight(
                subject: .project(worst.id), symbol: "arrow.down.right.circle", title: "\(worst.name) lost \(money(-worst.amountMinor))",
                detail: "It is finished, and cost more than it brought in.", tone: .critical
            ))
        }

        let failed = share(report.failedCostMinor, of: report.productionCostMinor)
        if report.failedCount >= 2, report.runCount >= 5, failed >= Decimal(string: "0.05")! {
            found.append(Insight(
                subject: .failures, symbol: "exclamationmark.arrow.circlepath", title: "Failed prints cost \(money(report.failedCostMinor))",
                detail: "That is \(percent(failed)) of production cost, from \(report.failedCount) of \(report.runCount) prints.", tone: .warning
            ))
        }

        // Finished jobs only, because an unfinished one has not cost its full amount yet.
        let done = records.projects.flatMap(\.jobs).filter { job in
            job.status == .completed && job.estimatedCostMinor > 0 && job.currencyCode == currencyCode
                && job.runs.contains { report.interval.contains($0.finishedAt) }
                && job.runs.allSatisfy { $0.currencyCode == currencyCode }
        }
        let estimated = done.reduce(0) { $0 + $1.estimatedCostMinor }
        let actual = done.flatMap(\.runs).reduce(0) { $0 + $1.actualCostMinor }
        let gap = share(actual - estimated, of: estimated)
        if done.count >= 3, abs(gap) >= Decimal(string: "0.1")! {
            found.append(Insight(
                subject: .estimates, symbol: "scope",
                title: "Prints cost \(percent(abs(gap))) \(gap > 0 ? "more" : "less") than planned",
                detail: "\(done.count) finished jobs: \(money(estimated)) estimated, \(money(actual)) in reality.",
                tone: gap > 0 ? .warning : .neutral
            ))
        }

        let paid = report.customerSpending.reduce(0) { $0 + $1.amountMinor }
        if report.customerSpending.count >= 3, let top = report.customerSpending.first, share(top.amountMinor, of: paid) >= Decimal(string: "0.5")! {
            found.append(Insight(
                subject: .customer(top.id), symbol: "person.crop.circle.badge.checkmark",
                title: "\(top.name) brought in \(percent(share(top.amountMinor, of: paid))) of customer payments",
                detail: "\(money(top.amountMinor)) before tax in this period.", tone: .neutral
            ))
        } else if let best = report.projectProfit.first, best.amountMinor > 0, report.projectProfit.count >= 2 {
            found.append(Insight(
                subject: .project(best.id), symbol: "trophy", title: "\(best.name) earned the most",
                detail: "\(money(best.amountMinor)) profit so far.", tone: .good
            ))
        }
        return found
    }
}
