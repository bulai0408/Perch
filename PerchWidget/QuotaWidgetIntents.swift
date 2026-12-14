import AppIntents
import Foundation
import WidgetKit

/// Selectable computer entity in the widget configuration sheet.
struct ComputerEntity: AppEntity, Hashable, Sendable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "电脑")
    static let defaultQuery = ComputerEntityQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct ComputerEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ComputerEntity] {
        let map = Dictionary(uniqueKeysWithValues: SharedStorage.loadComputers().map { ($0.id, $0) })
        return identifiers.compactMap { id in
            map[id].map { ComputerEntity(id: $0.id, name: $0.name) }
        }
    }

    func suggestedEntities() async throws -> [ComputerEntity] {
        SharedStorage.loadComputers().map { ComputerEntity(id: $0.id, name: $0.name) }
    }

    func defaultResult() async -> ComputerEntity? {
        nil
    }
}

/// Widget configuration: optionally pin a specific computer, or leave nil
/// to follow whichever computer is selected in Perch.
struct QuotaWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "额度小组件"
    static let description = IntentDescription("查看 magpie 的剩余额度与重置时间。")

    @Parameter(title: "电脑", description: "留空则跟随 Perch 当前选中的电脑")
    var computer: ComputerEntity?
}

/// Interactive refresh button on the widget: fetches fresh quota cards right
/// away without consuming the system's daily background timeline budget.
struct RefreshQuotaWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "刷新额度"
    static let description = IntentDescription("立刻从 magpie 读取最新额度。")

    @Parameter(title: "电脑 ID")
    var computerID: String?

    init() {}

    init(computerID: String?) {
        self.computerID = computerID
    }

    func perform() async throws -> some IntentResult {
        if let computer = SharedStorage.resolveComputer(id: computerID),
           let key = Keychain.read(raw: Keychain.computerAccount(computer.id)) {
            let client = QuotaClient(base: computer.address, key: key)
            if let fetched = try? await client.cardsWithData(timeout: 6) {
                SnapshotCache.shared.save(
                    fetched.data,
                    computer: computer.id,
                    name: "cards",
                    endpoint: QuotaClient.cardsPath
                )
            }
        }
        WidgetCenter.shared.reloadTimelines(ofKind: PerchWidgetKind.quotas)
        return .result()
    }
}
