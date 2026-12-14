import SwiftUI
import WidgetKit

@main
struct PerchWidgetBundle: WidgetBundle {
    var body: some Widget {
        QuotaWidget()
    }
}

struct QuotaWidget: Widget {
    let kind: String = PerchWidgetKind.quotas

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: QuotaWidgetConfigIntent.self,
            provider: QuotaWidgetProvider()
        ) { entry in
            QuotaWidgetView(entry: entry)
        }
        .configurationDisplayName("额度")
        .description("一眼看清剩余额度与重置时间，支持手动刷新。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryRectangular,
        ])
    }
}
