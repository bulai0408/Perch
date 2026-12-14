import Foundation
import WidgetKit

struct QuotaWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: QuotaWidgetSnapshot
}

struct QuotaWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> QuotaWidgetEntry {
        QuotaWidgetEntry(date: .now, snapshot: .placeholder())
    }

    func snapshot(for configuration: QuotaWidgetConfigIntent, in context: Context) async -> QuotaWidgetEntry {
        let now = Date.now
        if let cached = cachedSnapshot(computerID: configuration.computer?.id, now: now), cached.hasData {
            return QuotaWidgetEntry(date: now, snapshot: cached)
        }
        if context.isPreview {
            return QuotaWidgetEntry(date: now, snapshot: .placeholder(now: now))
        }
        let live = await fetchSnapshot(computerID: configuration.computer?.id, now: now)
        return QuotaWidgetEntry(date: now, snapshot: live)
    }

    func timeline(for configuration: QuotaWidgetConfigIntent, in context: Context) async -> Timeline<QuotaWidgetEntry> {
        let now = Date.now
        let snapshot = await fetchSnapshot(computerID: configuration.computer?.id, now: now)
        let entry = QuotaWidgetEntry(date: now, snapshot: snapshot)
        let next = QuotaWidgetRefreshPolicy.nextRefreshDate(from: now, snapshot: snapshot)
        return Timeline(entries: [entry], policy: .after(next))
    }

    // MARK: - Loading

    private func cachedSnapshot(computerID: String?, now: Date) -> QuotaWidgetSnapshot? {
        guard let computer = SharedStorage.resolveComputer(id: computerID) else { return nil }
        let history = loadHistory(computerID: computer.id)
        guard let entry = SnapshotCache.shared.load(computer: computer.id, name: "cards"),
              let cards = try? QuotaDecoding.cards(from: entry.body)
        else { return nil }
        return QuotaWidgetSnapshot.build(
            computer: computer,
            cards: cards,
            history: history,
            updatedAt: entry.savedAt,
            isOffline: false,
            now: now
        )
    }

    private func fetchSnapshot(computerID: String?, now: Date) async -> QuotaWidgetSnapshot {
        guard let computer = SharedStorage.resolveComputer(id: computerID) else {
            return .disconnected
        }
        let history = loadHistory(computerID: computer.id)
        let cachedEntry = SnapshotCache.shared.load(computer: computer.id, name: "cards")
        let cachedCards = cachedEntry.flatMap { try? QuotaDecoding.cards(from: $0.body) }

        guard let key = Keychain.read(raw: Keychain.computerAccount(computer.id)) else {
            if let cachedCards {
                return QuotaWidgetSnapshot.build(
                    computer: computer,
                    cards: cachedCards,
                    history: history,
                    updatedAt: cachedEntry?.savedAt,
                    isOffline: true,
                    errorMessage: "请打开 Perch 重新连接",
                    now: now
                )
            }
            return QuotaWidgetSnapshot(
                computerID: computer.id,
                computerName: computer.name,
                isConnected: true,
                hero: nil,
                items: [],
                health: .calm,
                updatedAt: nil,
                isOffline: true,
                errorMessage: "请打开 Perch 重新连接"
            )
        }

        let client = QuotaClient(base: computer.address, key: key)
        do {
            let fetched = try await client.cardsWithData(timeout: 6)
            SnapshotCache.shared.save(
                fetched.data,
                computer: computer.id,
                name: "cards",
                endpoint: QuotaClient.cardsPath,
                at: now
            )
            return QuotaWidgetSnapshot.build(
                computer: computer,
                cards: fetched.value,
                history: history,
                updatedAt: now,
                isOffline: false,
                now: now
            )
        } catch {
            // Permission errors drop cached quotas just like the main app.
            if error == .unauthorized || error == .forbidden {
                return QuotaWidgetSnapshot(
                    computerID: computer.id,
                    computerName: computer.name,
                    isConnected: true,
                    hero: nil,
                    items: [],
                    health: .calm,
                    updatedAt: nil,
                    isOffline: false,
                    errorMessage: shortError(error)
                )
            }
            if let cachedCards {
                return QuotaWidgetSnapshot.build(
                    computer: computer,
                    cards: cachedCards,
                    history: history,
                    updatedAt: cachedEntry?.savedAt,
                    isOffline: true,
                    errorMessage: shortError(error),
                    now: now
                )
            }
            return QuotaWidgetSnapshot(
                computerID: computer.id,
                computerName: computer.name,
                isConnected: true,
                hero: nil,
                items: [],
                health: .calm,
                updatedAt: nil,
                isOffline: true,
                errorMessage: shortError(error)
            )
        }
    }

    private func loadHistory(computerID: String) -> QuotaHistory? {
        guard let entry = SnapshotCache.shared.load(computer: computerID, name: "history") else { return nil }
        return QuotaHistoryDecoding.history(from: entry.body)
    }

    private func shortError(_ error: QuotaError) -> String {
        switch error {
        case .unreachable: "连不上电脑"
        case .timeout: "magpie 超时"
        case .localNetworkDenied: "缺少本地网络权限"
        case .unauthorized: "密钥对不上"
        case .forbidden: "密钥未开「可看额度」"
        case .other(let code): "读取失败（\(code)）"
        }
    }
}
