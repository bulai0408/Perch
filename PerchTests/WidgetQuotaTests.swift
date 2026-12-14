import Foundation
import Testing
@testable import Perch

struct WidgetQuotaTests {
    private let now = Date(timeIntervalSince1970: 1_760_000_000)

    private func makeCard(
        provider: String,
        alias: String,
        left: Double,
        resetsIn: TimeInterval? = 3600,
        off: Bool = false,
        error: String? = nil
    ) -> QuotaCard {
        QuotaCard(
            provider: provider,
            name: provider.capitalized,
            kind: "subscription",
            plan: nil,
            user: nil,
            alias: alias,
            seat: nil,
            from: nil,
            windows: [
                QuotaWindow(
                    name: "5h",
                    used: 100 - left,
                    remaining: left,
                    resetsAt: resetsIn.map { now.addingTimeInterval($0) },
                    display: nil,
                    unlimited: false,
                    text: false,
                    lane: nil
                ),
            ],
            balance: nil,
            error: error,
            asOf: now,
            readAt: now,
            last: false,
            off: off
        )
    }

    @Test func snapshotOrdersByLeastLeftAndSkipsOffOrErrored() {
        let computer = Computer(id: "c1", name: "office-mac", address: URL(string: "http://office-mac.local:3425")!, lastConnected: now)
        let cards = [
            makeCard(provider: "kimi", alias: "Kimi", left: 82),
            makeCard(provider: "claude", alias: "个人号", left: 12, resetsIn: 2400),
            makeCard(provider: "codex", alias: "工作号", left: 45, resetsIn: 5400),
            makeCard(provider: "claude", alias: "已停用", left: 5, off: true),
            makeCard(provider: "claude", alias: "读取失败", left: 3, error: "timeout"),
        ]

        let snapshot = QuotaWidgetSnapshot.build(computer: computer, cards: cards, updatedAt: now, now: now)
        #expect(snapshot.isConnected)
        #expect(snapshot.health == .tight)
        #expect(snapshot.hero?.card.title == "个人号")
        #expect(snapshot.hero?.left == 12)
        #expect(snapshot.items.map(\.title) == ["个人号", "工作号", "Kimi"])
    }

    @Test func refreshPolicyAdaptsToHealthOfflineAndUpcomingReset() {
        let computer = Computer(id: "c1", name: "office-mac", address: URL(string: "http://office-mac.local:3425")!, lastConnected: now)

        // Disconnected -> 60 min
        let disconnectedNext = QuotaWidgetRefreshPolicy.nextRefreshDate(from: now, snapshot: .disconnected)
        #expect(disconnectedNext.timeIntervalSince(now) == 60 * 60)

        // Calm with reset far away -> 30 min
        let calm = QuotaWidgetSnapshot.build(
            computer: computer,
            cards: [makeCard(provider: "claude", alias: "个人号", left: 60, resetsIn: 3 * 3600)],
            updatedAt: now,
            now: now
        )
        #expect(calm.health == .calm)
        #expect(QuotaWidgetRefreshPolicy.nextRefreshDate(from: now, snapshot: calm).timeIntervalSince(now) == 30 * 60)

        // Tight with reset far away -> 15 min
        let tight = QuotaWidgetSnapshot.build(
            computer: computer,
            cards: [makeCard(provider: "claude", alias: "个人号", left: 10, resetsIn: 3 * 3600)],
            updatedAt: now,
            now: now
        )
        #expect(tight.health == .tight)
        #expect(QuotaWidgetRefreshPolicy.nextRefreshDate(from: now, snapshot: tight).timeIntervalSince(now) == 15 * 60)

        // Offline -> backs off to 30 min even when cached data is tight
        let offline = QuotaWidgetSnapshot.build(
            computer: computer,
            cards: [makeCard(provider: "claude", alias: "个人号", left: 10, resetsIn: 8 * 60)],
            updatedAt: now,
            isOffline: true,
            now: now
        )
        #expect(QuotaWidgetRefreshPolicy.nextRefreshDate(from: now, snapshot: offline).timeIntervalSince(now) == 30 * 60)

        // Imminent reset in 10 min -> schedules refresh at reset + 60s (11 min)
        let resettingSoon = QuotaWidgetSnapshot.build(
            computer: computer,
            cards: [makeCard(provider: "claude", alias: "个人号", left: 40, resetsIn: 10 * 60)],
            updatedAt: now,
            now: now
        )
        #expect(QuotaWidgetRefreshPolicy.nextRefreshDate(from: now, snapshot: resettingSoon).timeIntervalSince(now) == 11 * 60)
    }

    @Test func migrateUserDefaultsCopiesOnceWithoutOverwriting() throws {
        let srcSuite = "perch.test.src.\(UUID().uuidString)"
        let dstSuite = "perch.test.dst.\(UUID().uuidString)"
        let src = try #require(UserDefaults(suiteName: srcSuite))
        let dst = try #require(UserDefaults(suiteName: dstSuite))
        defer {
            src.removePersistentDomain(forName: srcSuite)
            dst.removePersistentDomain(forName: dstSuite)
        }

        let oldComputer = Computer(id: "old", name: "old-mac", address: URL(string: "http://old-mac.local:3425")!, lastConnected: now)
        src.set(try JSONEncoder().encode([oldComputer]), forKey: SharedStorage.computersKey)
        src.set("old", forKey: SharedStorage.currentKey)

        SharedStorage.migrateUserDefaults(from: src, to: dst)
        #expect(SharedStorage.loadComputers(from: dst).map(\.id) == ["old"])
        #expect(SharedStorage.currentComputerID(from: dst) == "old")

        // Mutate destination and verify a second migration does not overwrite it.
        let newComputer = Computer(id: "new", name: "new-mac", address: URL(string: "http://new-mac.local:3425")!, lastConnected: now)
        dst.set(try JSONEncoder().encode([newComputer]), forKey: SharedStorage.computersKey)
        dst.set("new", forKey: SharedStorage.currentKey)

        SharedStorage.migrateUserDefaults(from: src, to: dst)
        #expect(SharedStorage.loadComputers(from: dst).map(\.id) == ["new"])
        #expect(SharedStorage.currentComputerID(from: dst) == "new")
    }

    @Test func migrateCacheCopiesWithoutOverwritingExistingFiles() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "perch-migrate-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let src = root.appending(path: "src", directoryHint: .isDirectory)
        let dst = root.appending(path: "dst", directoryHint: .isDirectory)

        let srcCache = SnapshotCache(root: src)
        let dstCache = SnapshotCache(root: dst)
        srcCache.save(Data("old-cards".utf8), computer: "c1", name: "cards", endpoint: "/v1/magpie/quotas/cards", at: now)
        srcCache.save(Data("old-history".utf8), computer: "c1", name: "history", endpoint: "/v1/magpie/quotas/history", at: now)
        dstCache.save(Data("new-cards".utf8), computer: "c1", name: "cards", endpoint: "/v1/magpie/quotas/cards", at: now.addingTimeInterval(60))

        SharedStorage.migrateCache(from: src, to: dst)

        #expect(dstCache.load(computer: "c1", name: "cards")?.body == Data("new-cards".utf8))
        #expect(dstCache.load(computer: "c1", name: "history")?.body == Data("old-history".utf8))
    }
}
