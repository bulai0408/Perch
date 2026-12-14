import Foundation

/// One account row shown in the medium quota widget: its tightest window,
/// remaining percentage and reset time.
struct QuotaWidgetItem: Equatable, Sendable, Identifiable {
    var id: String
    var title: String
    var windowLabel: String
    var left: Double
    var used: Double
    var resetsAt: Date?
    var tone: BarTone
    var runOut: RunOut?
}

/// Pure, Codable-free snapshot rendered by `PerchWidget` across all families.
struct QuotaWidgetSnapshot: Equatable, Sendable {
    var computerID: String?
    var computerName: String?
    var isConnected: Bool
    var hero: QuotaHero?
    var items: [QuotaWidgetItem]
    var health: QuotaHealth
    var updatedAt: Date?
    var isOffline: Bool
    var errorMessage: String?

    var hasData: Bool { hero != nil || !items.isEmpty }

    /// Builds a widget snapshot from quota cards (live or cached).
    static func build(
        computer: Computer?,
        cards: [QuotaCard],
        history: QuotaHistory? = nil,
        updatedAt: Date?,
        isOffline: Bool = false,
        errorMessage: String? = nil,
        now: Date = .now
    ) -> QuotaWidgetSnapshot {
        let runOutFor: (QuotaCard) -> RunOut? = { card in
            RunOutEstimate.first(card: card, history: history, reads: [:], now: now)
        }
        let hero = QuotaHero.pick(cards, runOut: runOutFor)
        let health = QuotaHealth.of(cards, runOut: runOutFor)

        let items: [QuotaWidgetItem] = cards
            .filter { QuotaHealth.counts($0) }
            .compactMap { card -> QuotaWidgetItem? in
                guard let least = card.leastLeft else { return nil }
                let line = runOutFor(card)
                return QuotaWidgetItem(
                    id: card.id,
                    title: card.title,
                    windowLabel: WindowKind.label(least.window),
                    left: least.left,
                    used: least.used,
                    resetsAt: least.window.resetsAt,
                    tone: BarTone.of(used: least.used),
                    runOut: line?.window == least.window.name ? line : nil
                )
            }
            .sorted { a, b in
                if a.left != b.left { return a.left < b.left }
                switch (a.resetsAt, b.resetsAt) {
                case let (x?, y?) where x != y: return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a.title < b.title
                }
            }

        return QuotaWidgetSnapshot(
            computerID: computer?.id,
            computerName: computer?.name,
            isConnected: computer != nil,
            hero: hero,
            items: items,
            health: health,
            updatedAt: updatedAt,
            isOffline: isOffline,
            errorMessage: errorMessage
        )
    }

    /// Empty state when no computer is connected yet.
    static let disconnected = QuotaWidgetSnapshot(
        computerID: nil,
        computerName: nil,
        isConnected: false,
        hero: nil,
        items: [],
        health: .calm,
        updatedAt: nil,
        isOffline: false,
        errorMessage: nil
    )

    /// Placeholder snapshot for WidgetKit gallery and redacted loading state.
    static func placeholder(now: Date = .now) -> QuotaWidgetSnapshot {
        let cards = [
            QuotaCard(
                provider: "claude",
                name: "Claude",
                kind: "subscription",
                plan: "Max",
                user: nil,
                alias: "个人号",
                seat: nil,
                from: nil,
                windows: [
                    QuotaWindow(name: "5h", used: 72, remaining: 28, resetsAt: now.addingTimeInterval(42 * 60), display: nil, unlimited: false, text: false, lane: nil),
                    QuotaWindow(name: "7d", used: 38, remaining: 62, resetsAt: now.addingTimeInterval(3 * 86400), display: nil, unlimited: false, text: false, lane: nil),
                ],
                balance: nil,
                error: nil,
                asOf: now,
                readAt: now,
                last: true
            ),
            QuotaCard(
                provider: "codex",
                name: "Codex",
                kind: "subscription",
                plan: "Pro",
                user: nil,
                alias: "工作号",
                seat: nil,
                from: nil,
                windows: [
                    QuotaWindow(name: "5h", used: 35, remaining: 65, resetsAt: now.addingTimeInterval(155 * 60), display: nil, unlimited: false, text: false, lane: nil),
                ],
                balance: nil,
                error: nil,
                asOf: now,
                readAt: now,
                last: false
            ),
            QuotaCard(
                provider: "kimi",
                name: "Kimi",
                kind: "subscription",
                plan: nil,
                user: nil,
                alias: "Kimi",
                seat: nil,
                from: nil,
                windows: [
                    QuotaWindow(name: "5h", used: 18, remaining: 82, resetsAt: now.addingTimeInterval(4 * 3600), display: nil, unlimited: false, text: false, lane: nil),
                ],
                balance: nil,
                error: nil,
                asOf: now,
                readAt: now,
                last: false
            ),
        ]
        let computer = Computer(id: "preview", name: "office-mac", address: URL(string: "http://office-mac.local:3425")!, lastConnected: now)
        return build(computer: computer, cards: cards, updatedAt: now, now: now)
    }
}

/// Adaptive WidgetKit background refresh policy respecting Apple's daily
/// timeline budget (~40–70 reloads/day).
enum QuotaWidgetRefreshPolicy {
    static let tightInterval: TimeInterval = 15 * 60
    static let calmInterval: TimeInterval = 30 * 60
    static let offlineInterval: TimeInterval = 30 * 60
    static let disconnectedInterval: TimeInterval = 60 * 60
    /// Minimum delay when pulling refresh forward for an imminent reset.
    static let minResetInterval: TimeInterval = 5 * 60

    static func interval(for snapshot: QuotaWidgetSnapshot) -> TimeInterval {
        if !snapshot.isConnected { return disconnectedInterval }
        if snapshot.isOffline { return offlineInterval }
        return snapshot.health == .tight ? tightInterval : calmInterval
    }

    static func nextRefreshDate(from now: Date, snapshot: QuotaWidgetSnapshot) -> Date {
        let baseInterval = interval(for: snapshot)
        let defaultNext = now.addingTimeInterval(baseInterval)

        // If the tightest window resets soon, schedule a refresh 60 s after
        // reset so the widget picks up the fresh allowance without hammering.
        if snapshot.isConnected, !snapshot.isOffline,
           let resetsAt = snapshot.hero?.window.resetsAt {
            let afterReset = resetsAt.addingTimeInterval(60)
            let earliest = now.addingTimeInterval(minResetInterval)
            if afterReset >= earliest, afterReset < defaultNext {
                return afterReset
            }
        }
        return defaultNext
    }
}
