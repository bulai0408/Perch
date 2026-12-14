import AppIntents
import SwiftUI
import WidgetKit

struct QuotaWidgetView: View {
    let entry: QuotaWidgetEntry
    @Environment(\.widgetFamily) private var family

    private var snapshot: QuotaWidgetSnapshot { entry.snapshot }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallQuotaView(snapshot: snapshot, now: entry.date)
            case .systemMedium:
                MediumQuotaView(snapshot: snapshot, now: entry.date)
            case .accessoryCircular:
                AccessoryCircularQuotaView(snapshot: snapshot)
            case .accessoryRectangular:
                AccessoryRectangularQuotaView(snapshot: snapshot, now: entry.date)
            default:
                SmallQuotaView(snapshot: snapshot, now: entry.date)
            }
        }
        .containerBackground(for: .widget) {
            WidgetSkyBackground(health: snapshot.health, offline: snapshot.isOffline)
        }
    }
}

// MARK: - Background

private struct WidgetSkyBackground: View {
    let health: QuotaHealth
    let offline: Bool

    private var tight: Bool { health == .tight && !offline }

    var body: some View {
        ZStack(alignment: .top) {
            Color("paper")
            RadialGradient(
                gradient: Gradient(stops: [
                    .init(color: tight ? Color("skyTightA") : Color("skyCalmA"), location: 0),
                    .init(color: .clear, location: 0.8),
                ]),
                center: UnitPoint(x: 0.25, y: 0),
                startRadius: 0,
                endRadius: 220
            )
            .opacity(offline ? 0.35 : 0.9)
        }
    }
}

// MARK: - Small

private struct SmallQuotaView: View {
    let snapshot: QuotaWidgetSnapshot
    let now: Date

    var body: some View {
        if !snapshot.isConnected {
            EmptyWidgetView(title: "未连接电脑", subtitle: "打开 Perch 连接 magpie")
        } else if let hero = snapshot.hero {
            VStack(alignment: .leading, spacing: 0) {
                header
                Spacer(minLength: 4)
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(verbatim: "\(Int(hero.left.rounded()))")
                        .font(.system(size: 40, weight: .regular, design: .serif).monospacedDigit())
                        .tracking(-1)
                    Text(verbatim: "%")
                        .font(.system(size: 18, weight: .regular, design: .serif))
                    Text("剩")
                        .font(.system(size: 12))
                        .foregroundStyle(Color("ink2"))
                        .padding(.leading, 3)
                }
                .foregroundStyle(hero.tone.numberColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

                WidgetProgressBar(used: hero.used, tone: hero.tone)
                    .padding(.top, 6)

                Spacer(minLength: 6)

                Text(verbatim: "\(hero.card.title) · \(WindowKind.label(hero.window))")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color("ink"))
                    .lineLimit(1)

                resetLine(for: hero.window.resetsAt)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                header
                Spacer()
                EmptyWidgetView(
                    title: snapshot.errorMessage ?? "暂无额度数据",
                    subtitle: snapshot.isOffline ? "点右上角重试" : "打开 Perch 刷新"
                )
                Spacer()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(snapshot.isOffline ? Color("warn") : (snapshot.health == .tight ? Color("bad") : Color("good")))
                .frame(width: 6, height: 6)
            Text(verbatim: snapshot.computerName ?? "Perch")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color("ink2"))
                .lineLimit(1)
            Spacer(minLength: 4)
            RefreshButton(computerID: snapshot.computerID)
        }
    }

    @ViewBuilder
    private func resetLine(for resetsAt: Date?) -> some View {
        HStack(spacing: 4) {
            if let resetsAt, resetsAt > now {
                Text(verbatim: QuotaFormat.resets(resetsAt, now: now) ?? "")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color("ink2"))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            } else if let updatedAt = snapshot.updatedAt {
                Text(verbatim: updatedLabel(updatedAt))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color("ink2"))
                    .lineLimit(1)
            }
            if snapshot.isOffline {
                Spacer(minLength: 2)
                Image(systemName: "wifi.slash")
                    .font(.system(size: 9))
                    .foregroundStyle(Color("warn"))
            }
        }
    }

    private func updatedLabel(_ date: Date) -> String {
        "\(QuotaFormat.ago(date, now: now))读取"
    }
}

// MARK: - Medium

private struct MediumQuotaView: View {
    let snapshot: QuotaWidgetSnapshot
    let now: Date

    var body: some View {
        if !snapshot.isConnected {
            EmptyWidgetView(title: "未连接电脑", subtitle: "打开 Perch 添加运行 magpie 的电脑")
        } else if !snapshot.items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                header
                Divider().overlay(Color("hairline"))
                VStack(spacing: 7) {
                    ForEach(snapshot.items.prefix(3)) { item in
                        MediumQuotaRow(item: item, now: now)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                header
                Spacer()
                EmptyWidgetView(
                    title: snapshot.errorMessage ?? "暂无额度数据",
                    subtitle: snapshot.isOffline ? "连不上电脑，点右上角重试" : "打开 Perch 查看详情"
                )
                Spacer()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(snapshot.isOffline ? Color("warn") : (snapshot.health == .tight ? Color("bad") : Color("good")))
                .frame(width: 6, height: 6)
            Text(verbatim: snapshot.computerName ?? "Perch")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color("ink"))
                .lineLimit(1)
            if let updatedAt = snapshot.updatedAt {
                Text(verbatim: snapshot.isOffline ? "离线 · \(QuotaFormat.ago(updatedAt, now: now))" : QuotaFormat.ago(updatedAt, now: now))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(snapshot.isOffline ? Color("warn") : Color("ink2"))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            RefreshButton(computerID: snapshot.computerID)
        }
    }
}

private struct MediumQuotaRow: View {
    let item: QuotaWidgetItem
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(verbatim: item.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color("ink"))
                        .lineLimit(1)
                    Text(verbatim: item.windowLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(Color("ink2"))
                        .lineLimit(1)
                }
                WidgetProgressBar(used: item.used, tone: item.tone)
            }

            VStack(alignment: .trailing, spacing: 1) {
                Text(verbatim: QuotaFormat.percent(item.left))
                    .font(.system(size: 16, weight: .medium, design: .serif).monospacedDigit())
                    .foregroundStyle(item.tone.numberColor)
                    .lineLimit(1)
                if let resetsAt = item.resetsAt, let text = QuotaFormat.resets(resetsAt, now: now) {
                    Text(verbatim: text)
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Color("ink2"))
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 74, alignment: .trailing)
        }
    }
}

// MARK: - Lock Screen

private struct AccessoryCircularQuotaView: View {
    let snapshot: QuotaWidgetSnapshot

    var body: some View {
        if let hero = snapshot.hero {
            Gauge(value: min(max(hero.left, 0), 100), in: 0...100) {
                Text("额度")
            } currentValueLabel: {
                Text(verbatim: "\(Int(hero.left.rounded()))%")
                    .font(.system(size: 14, weight: .semibold, design: .serif).monospacedDigit())
            }
            .gaugeStyle(.accessoryCircular)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "gauge.with.dots.needle.bottom.50percent")
                    .font(.system(size: 18))
            }
        }
    }
}

private struct AccessoryRectangularQuotaView: View {
    let snapshot: QuotaWidgetSnapshot
    let now: Date

    var body: some View {
        if let hero = snapshot.hero {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(verbatim: hero.card.title)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(verbatim: QuotaFormat.percent(hero.left))
                        .font(.headline.monospacedDigit())
                }
                ProgressView(value: min(max(hero.used, 0), 100), total: 100)
                if let text = QuotaFormat.resets(hero.window.resetsAt, now: now) {
                    Text(verbatim: "\(WindowKind.label(hero.window)) · \(text)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("Perch")
                    .font(.headline)
                Text(verbatim: snapshot.isConnected ? (snapshot.errorMessage ?? "暂无额度数据") : "打开 Perch 连接")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - Pieces

private struct RefreshButton: View {
    let computerID: String?

    var body: some View {
        Button(intent: RefreshQuotaWidgetIntent(computerID: computerID)) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color("ink2"))
                .frame(width: 22, height: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct WidgetProgressBar: View {
    let used: Double
    let tone: BarTone

    var body: some View {
        GeometryReader { geo in
            let fraction = min(max(used, 0), 100) / 100
            ZStack(alignment: .leading) {
                Capsule().fill(Color("track"))
                Capsule()
                    .fill(tone.color)
                    .frame(width: max(3, geo.size.width * fraction))
            }
        }
        .frame(height: 4)
    }
}

private struct EmptyWidgetView: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color("ink"))
                .lineLimit(2)
            Text(verbatim: subtitle)
                .font(.system(size: 11))
                .foregroundStyle(Color("ink2"))
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Previews

#Preview("Small", as: .systemSmall) {
    QuotaWidget()
} timeline: {
    QuotaWidgetEntry(date: .now, snapshot: .placeholder())
}

#Preview("Medium", as: .systemMedium) {
    QuotaWidget()
} timeline: {
    QuotaWidgetEntry(date: .now, snapshot: .placeholder())
}
