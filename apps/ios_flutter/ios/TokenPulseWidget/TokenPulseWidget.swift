// TokenPulseWidget.swift
//
// SwiftUI WidgetKit template for the TokenPulse iOS app (iOS 16+).
//
// This file is a template: the iOS Flutter template generated on Windows has no
// Widget Extension target yet. Follow ios/WIDGET_SETUP.md to add the extension
// in Xcode, replace the generated Swift file with this one and enable the App
// Group on both targets. There must be exactly one @main entry point in the
// extension target — it lives at the bottom of this file (TokenPulseWidgetBundle).
//
// Data contract (all keys snake_case, written by lib/services/widget_bridge.dart
// through home_widget's saveWidgetData into UserDefaults(suiteName: appGroupId)):
//   tp_today_tokens            Int     today's total tokens
//   tp_today_cost_usd          Double  today's estimated cost in USD
//   tp_today_cache_hit_rate    Double? cache hit rate 0..1 (absent when unknown)
//   tp_top_harness             String  display name of the top harness today
//   tp_top_harness_id          String  harness id (may be empty)
//   tp_top_harness_tokens      Int     tokens of the top harness
//   tp_top_model               String  canonical model with the most tokens
//   tp_top_model_tokens        Int     tokens of the top model
//   tp_updated_at              String  ISO-8601 UTC timestamp of the snapshot

import Foundation
import SwiftUI
import WidgetKit

// MARK: - Shared contract

private enum WidgetConstants {
    /// Must match AppConstants.appGroupId (lib/core/constants/app_constants.dart)
    /// and the App Group enabled in both targets' entitlements.
    static let appGroupId = "group.com.example.tokenpulse"

    /// Must match AppConstants.widgetKind and the `kind` of TokenPulseWidget.
    static let kind = "TokenPulseWidget"

    enum Key {
        static let todayTokens = "tp_today_tokens"
        static let todayCostUsd = "tp_today_cost_usd"
        static let todayCacheHitRate = "tp_today_cache_hit_rate"
        static let topHarness = "tp_top_harness"
        static let topHarnessId = "tp_top_harness_id"
        static let topHarnessTokens = "tp_top_harness_tokens"
        static let topModel = "tp_top_model"
        static let topModelTokens = "tp_top_model_tokens"
        static let updatedAt = "tp_updated_at"
    }
}

// MARK: - Snapshot

struct TokenPulseSnapshot {
    var todayTokens: Int = 0
    var todayCostUsd: Double = 0
    var todayCacheHitRate: Double?
    var topHarnessName: String?
    var topHarnessId: String?
    var topHarnessTokens: Int?
    var topModelName: String?
    var topModelTokens: Int?
    var updatedAt: Date?

    var hasData: Bool { updatedAt != nil }

    static let placeholder = TokenPulseSnapshot(
        todayTokens: 128_000,
        todayCostUsd: 1.23,
        todayCacheHitRate: 0.64,
        topHarnessName: "Claude Code",
        topHarnessId: "claude-code",
        topHarnessTokens: 76_800,
        topModelName: "claude-sonnet-4",
        topModelTokens: 74_000,
        updatedAt: Date()
    )

    static func load(from defaults: UserDefaults?) -> TokenPulseSnapshot {
        guard let defaults else { return TokenPulseSnapshot() }
        var snapshot = TokenPulseSnapshot()
        snapshot.todayTokens = integer(defaults, WidgetConstants.Key.todayTokens) ?? 0
        snapshot.todayCostUsd = double(defaults, WidgetConstants.Key.todayCostUsd) ?? 0
        snapshot.todayCacheHitRate = double(defaults, WidgetConstants.Key.todayCacheHitRate)
        snapshot.topHarnessName = string(defaults, WidgetConstants.Key.topHarness)
        snapshot.topHarnessId = string(defaults, WidgetConstants.Key.topHarnessId)
        snapshot.topHarnessTokens = integer(defaults, WidgetConstants.Key.topHarnessTokens)
        snapshot.topModelName = string(defaults, WidgetConstants.Key.topModel)
        snapshot.topModelTokens = integer(defaults, WidgetConstants.Key.topModelTokens)
        snapshot.updatedAt = parseDate(string(defaults, WidgetConstants.Key.updatedAt))
        return snapshot
    }

    private static func integer(_ defaults: UserDefaults, _ key: String) -> Int? {
        (defaults.object(forKey: key) as? NSNumber)?.intValue
    }

    private static func double(_ defaults: UserDefaults, _ key: String) -> Double? {
        (defaults.object(forKey: key) as? NSNumber)?.doubleValue
    }

    private static func string(_ defaults: UserDefaults, _ key: String) -> String? {
        guard let value = defaults.object(forKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func parseDate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: raw) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }
}

// MARK: - Timeline

struct TokenPulseEntry: TimelineEntry {
    let date: Date
    let snapshot: TokenPulseSnapshot
}

struct TokenPulseProvider: TimelineProvider {
    private func currentSnapshot() -> TokenPulseSnapshot {
        TokenPulseSnapshot.load(from: UserDefaults(suiteName: WidgetConstants.appGroupId))
    }

    func placeholder(in context: Context) -> TokenPulseEntry {
        TokenPulseEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (TokenPulseEntry) -> Void) {
        let snapshot = context.isPreview ? TokenPulseSnapshot.placeholder : currentSnapshot()
        completion(TokenPulseEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TokenPulseEntry>) -> Void) {
        // The Flutter app pushes a fresh snapshot on every successful Overview
        // refresh and reloads timelines through home_widget.updateWidget. This
        // fallback entry keeps the widget alive between refreshes without
        // performing any network work in the extension.
        let entry = TokenPulseEntry(date: Date(), snapshot: currentSnapshot())
        let refresh = Date().addingTimeInterval(15 * 60)
        completion(Timeline(entries: [entry], policy: .after(refresh)))
    }
}

// MARK: - Theme (matches AppPalette in lib/core/theme/app_theme.dart)

private extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1.0
        )
    }
}

private struct WidgetTheme {
    let background: [Color]
    let ink: Color
    let secondary: Color
    let accent: Color
    let accentBright: Color
    let coral: Color
    let card: Color

    static func of(_ scheme: ColorScheme) -> WidgetTheme {
        if scheme == .dark {
            return WidgetTheme(
                background: [Color(hex: 0x071016), Color(hex: 0x0A1A20), Color(hex: 0x081218)],
                ink: Color(hex: 0xEAF6F8),
                secondary: Color(hex: 0xA8BEC6),
                accent: Color(hex: 0x3FE0D0),
                accentBright: Color(hex: 0x56E8D6),
                coral: Color(hex: 0xFF7A63),
                card: Color.white.opacity(0.08)
            )
        }
        return WidgetTheme(
            background: [Color(hex: 0xEEF3F7), Color(hex: 0xE4EEF4), Color(hex: 0xF4F7F2)],
            ink: Color(hex: 0x0C1B26),
            secondary: Color(hex: 0x4A5D6B),
            accent: Color(hex: 0x0A7F8C),
            accentBright: Color(hex: 0x12B5C4),
            coral: Color(hex: 0xE8492F),
            card: Color.white.opacity(0.55)
        )
    }
}

// MARK: - Formatting

private enum WidgetFormat {
    static func compact(_ value: Int) -> String {
        let amount = Double(value)
        if amount >= 1_000_000_000 { return trimmed(amount / 1_000_000_000, decimals: 2) + "B" }
        if amount >= 1_000_000 { return trimmed(amount / 1_000_000, decimals: 2) + "M" }
        if amount >= 1_000 { return trimmed(amount / 1_000, decimals: 1) + "K" }
        return "\(value)"
    }

    private static func trimmed(_ value: Double, decimals: Int) -> String {
        var text = String(format: "%.\(decimals)f", value)
        while text.contains(".") && (text.hasSuffix("0") || text.hasSuffix(".")) {
            text.removeLast()
        }
        return text
    }

    static func usd(_ value: Double) -> String {
        String(format: "$%.2f", value)
    }

    static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.0f%%", min(max(value, 0), 1) * 100)
    }

    static func updated(_ date: Date?) -> String {
        guard let date else { return "尚未同步" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return "更新于 \(formatter.string(from: date))"
    }
}

// MARK: - Views

struct TokenPulseEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: TokenPulseEntry

    var body: some View {
        let theme = WidgetTheme.of(colorScheme)
        Group {
            if entry.snapshot.hasData {
                switch family {
                case .systemMedium:
                    MediumWidgetView(snapshot: entry.snapshot, theme: theme)
                default:
                    SmallWidgetView(snapshot: entry.snapshot, theme: theme)
                }
            } else {
                UnsyncedWidgetView(theme: theme)
            }
        }
        .widgetBackground(
            LinearGradient(colors: theme.background, startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }
}

private struct WidgetHeader: View {
    let theme: WidgetTheme
    var caption: String = "今日"

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(theme.accent)
                .frame(width: 6, height: 6)
            Text("TokenPulse")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.secondary)
            Spacer(minLength: 0)
            Text(caption)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(theme.secondary)
        }
    }
}

private struct SmallWidgetView: View {
    let snapshot: TokenPulseSnapshot
    let theme: WidgetTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            WidgetHeader(theme: theme)
            Spacer(minLength: 2)
            Text(WidgetFormat.compact(snapshot.todayTokens))
                .font(.system(size: 30, weight: .heavy).monospacedDigit())
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            Text("tokens")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondary)
            Spacer(minLength: 2)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(WidgetFormat.usd(snapshot.todayCostUsd))
                    .font(.system(size: 15, weight: .bold).monospacedDigit())
                    .foregroundStyle(theme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Text(WidgetFormat.updated(snapshot.updatedAt))
                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(16)
    }
}

private struct MediumWidgetView: View {
    let snapshot: TokenPulseSnapshot
    let theme: WidgetTheme

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                WidgetHeader(theme: theme)
                Spacer(minLength: 2)
                Text(WidgetFormat.compact(snapshot.todayTokens))
                    .font(.system(size: 32, weight: .heavy).monospacedDigit())
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                Text("tokens · \(WidgetFormat.usd(snapshot.todayCostUsd))")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(theme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                Text("Cache 命中 \(WidgetFormat.percent(snapshot.todayCacheHitRate))")
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                TopRow(
                    title: "Top Harness",
                    name: snapshot.topHarnessName ?? "—",
                    tokens: snapshot.topHarnessTokens,
                    tint: theme.accent,
                    theme: theme
                )
                TopRow(
                    title: "Top Model",
                    name: snapshot.topModelName ?? "—",
                    tokens: snapshot.topModelTokens,
                    tint: theme.coral,
                    theme: theme
                )
                Spacer(minLength: 0)
                Text(WidgetFormat.updated(snapshot.updatedAt))
                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(16)
    }
}

private struct TopRow: View {
    let title: String
    let name: String
    let tokens: Int?
    let tint: Color
    let theme: WidgetTheme

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(tint)
                .frame(width: 3, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(theme.secondary)
                Text(name)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if let tokens {
                    Text("\(WidgetFormat.compact(tokens)) tokens")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(theme.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
    }
}

private struct UnsyncedWidgetView: View {
    let theme: WidgetTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(theme: theme, caption: "未同步")
            Spacer(minLength: 2)
            Text("—")
                .font(.system(size: 30, weight: .heavy))
                .foregroundStyle(theme.ink)
            Text("打开 TokenPulse 并刷新概览后，这里会显示今日用量。")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(theme.secondary)
                .lineLimit(3)
                .minimumScaleFactor(0.75)
        }
        .padding(16)
    }
}

// MARK: - Widget configuration

struct TokenPulseWidget: Widget {
    private var base: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetConstants.kind, provider: TokenPulseProvider()) { entry in
            TokenPulseEntryView(entry: entry)
        }
        .configurationDisplayName("TokenPulse 今日用量")
        .description("今日 Token 消耗、估算成本与 Top Harness / 模型。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }

    var body: some WidgetConfiguration {
        if #available(iOS 17.0, *) {
            base.contentMarginsDisabled()
        } else {
            base
        }
    }
}

/// The single @main entry point of the Widget Extension target.
@main
struct TokenPulseWidgetBundle: WidgetBundle {
    var body: some Widget {
        TokenPulseWidget()
    }
}

private extension View {
    @ViewBuilder
    func widgetBackground(_ background: some View) -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) { background }
        } else {
            self.background(background)
        }
    }
}

#Preview("Small", as: .systemSmall) {
    TokenPulseEntryView(entry: TokenPulseEntry(date: Date(), snapshot: .placeholder))
}

#Preview("Medium", as: .systemMedium) {
    TokenPulseEntryView(entry: TokenPulseEntry(date: Date(), snapshot: .placeholder))
}
