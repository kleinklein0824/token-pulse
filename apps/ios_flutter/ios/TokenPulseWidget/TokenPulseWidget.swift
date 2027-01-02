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
// Families: systemSmall / systemMedium (Home Screen + StandBy) and
// accessoryCircular / accessoryRectangular (Lock Screen + StandBy).
//
// Visual system: Obsidian Neon in dark mode (#050509 → #0C0812 backdrop, pink
// #FF2E93 / #FF6EB8 metrics, violet #6C4BD8 whisper, 1px glass border and a
// faint pulse line), with a readable Porcelain Frost counterpart in light mode.
// No network work, API keys or device identifiers are read in the extension.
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
    let isDark: Bool
    let background: [Color]
    let ink: Color
    let secondary: Color
    let accent: Color
    let accentBright: Color
    let violet: Color
    let coral: Color
    let card: Color
    let border: Color

    static func of(_ scheme: ColorScheme) -> WidgetTheme {
        if scheme == .dark {
            // Obsidian Neon: #050509 → #0C0812, pink #FF2E93 / #FF6EB8, violet #6C4BD8.
            return WidgetTheme(
                isDark: true,
                background: [Color(hex: 0x050509), Color(hex: 0x0C0812), Color(hex: 0x050408)],
                ink: Color(hex: 0xF8F1F5),
                secondary: Color(hex: 0xB9ACB5),
                accent: Color(hex: 0xFF2E93),
                accentBright: Color(hex: 0xFF6EB8),
                violet: Color(hex: 0x6C4BD8),
                coral: Color(hex: 0xFF7A59),
                card: Color.white.opacity(0.06),
                border: Color.white.opacity(0.14)
            )
        }
        // Porcelain Frost light counterpart: same structure, darker accents so
        // small figures keep WCAG contrast on the light glass background.
        return WidgetTheme(
            isDark: false,
            background: [Color(hex: 0xEEF3F7), Color(hex: 0xE4EEF4), Color(hex: 0xF4F7F2)],
            ink: Color(hex: 0x0C1B26),
            secondary: Color(hex: 0x4A5D6B),
            accent: Color(hex: 0x086370),
            accentBright: Color(hex: 0x0A7584),
            violet: Color(hex: 0x5B3FC4),
            coral: Color(hex: 0xC23A22),
            card: Color.white.opacity(0.55),
            border: Color(hex: 0x0C1B26).opacity(0.12)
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

// MARK: - Decoration

/// Faint heartbeat line used in widget headers and as a whisper of the
/// Obsidian Neon "pulse" identity. Pure vector, no assets required.
private struct PulseDecorShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        let mid = rect.midY
        path.move(to: CGPoint(x: rect.minX, y: mid))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.32, y: mid))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.42, y: rect.minY + h * 0.08))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.52, y: rect.maxY - h * 0.08))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.62, y: rect.minY + h * 0.28))
        path.addLine(to: CGPoint(x: rect.minX + w * 0.70, y: mid))
        path.addLine(to: CGPoint(x: rect.maxX, y: mid))
        return path
    }
}

private struct BrandPulseLine: View {
    let theme: WidgetTheme

    var body: some View {
        PulseDecorShape()
            .stroke(
                LinearGradient(
                    colors: [
                        theme.accent.opacity(0.0),
                        theme.accent,
                        theme.accentBright,
                        theme.violet,
                        theme.accent.opacity(0.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
            )
            .opacity(theme.isDark ? 0.9 : 0.75)
    }
}

private struct WidgetBackdrop: View {
    let theme: WidgetTheme

    var body: some View {
        ZStack {
            LinearGradient(colors: theme.background, startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle()
                .fill(theme.accent.opacity(theme.isDark ? 0.16 : 0.08))
                .frame(width: 190, height: 190)
                .blur(radius: 62)
                .offset(x: 96, y: -84)
            Circle()
                .fill(theme.violet.opacity(theme.isDark ? 0.26 : 0.10))
                .frame(width: 170, height: 170)
                .blur(radius: 70)
                .offset(x: -96, y: 84)
        }
        .clipped()
    }
}

/// 1px glass rim for Home Screen / StandBy widgets. Faintly pink at the top
/// leading edge, white in the middle and violet at the bottom trailing edge.
private struct WidgetGlassBorder: View {
    let theme: WidgetTheme

    var body: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(
                LinearGradient(
                    colors: [
                        theme.accent.opacity(theme.isDark ? 0.55 : 0.35),
                        Color.white.opacity(theme.isDark ? 0.20 : 0.55),
                        theme.violet.opacity(theme.isDark ? 0.55 : 0.30)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
            .allowsHitTesting(false)
    }
}

// MARK: - Views

struct TokenPulseEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: TokenPulseEntry

    private var isHomeWidget: Bool {
        family == .systemSmall || family == .systemMedium
    }

    var body: some View {
        let theme = WidgetTheme.of(colorScheme)
        Group {
            switch family {
            case .accessoryCircular:
                AccessoryCircularWidgetView(snapshot: entry.snapshot, theme: theme)
            case .accessoryRectangular:
                AccessoryRectangularWidgetView(snapshot: entry.snapshot, theme: theme)
            case .systemMedium:
                if entry.snapshot.hasData {
                    MediumWidgetView(snapshot: entry.snapshot, theme: theme)
                } else {
                    UnsyncedWidgetView(theme: theme)
                }
            default:
                if entry.snapshot.hasData {
                    SmallWidgetView(snapshot: entry.snapshot, theme: theme)
                } else {
                    UnsyncedWidgetView(theme: theme)
                }
            }
        }
        .widgetBackground(WidgetBackdrop(theme: theme))
        .overlay {
            if isHomeWidget {
                WidgetGlassBorder(theme: theme)
            }
        }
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
                .shadow(color: theme.accent.opacity(theme.isDark ? 0.75 : 0), radius: 4)
            Text("TokenPulse")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(theme.ink)
                .lineLimit(1)
            BrandPulseLine(theme: theme)
                .frame(width: 26, height: 9)
            Spacer(minLength: 0)
            Text(caption)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(theme.secondary)
                .lineLimit(1)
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
                    .foregroundStyle(theme.accentBright)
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
                    .foregroundStyle(theme.accentBright)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("Cache 命中")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(theme.secondary)
                    Text(WidgetFormat.percent(snapshot.todayCacheHitRate))
                        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(theme.accentBright)
                }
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
                    tint: theme.violet,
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
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(theme.border, lineWidth: 1)
            )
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
                .shadow(color: tint.opacity(theme.isDark ? 0.6 : 0), radius: 3)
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

// MARK: - Lock Screen / StandBy accessories

/// accessoryCircular: a ring for today's Cache hit rate (or, when the rate is
/// unknown, today's compact token total inside a plain track — no fabricated
/// progress). Tapping opens the app via the system widget tap behaviour.
private struct AccessoryCircularWidgetView: View {
    let snapshot: TokenPulseSnapshot
    let theme: WidgetTheme

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let hasCacheHit = snapshot.todayCacheHitRate != nil
            let hit = min(max(snapshot.todayCacheHitRate ?? 0, 0), 1)

            ZStack {
                Circle()
                    .stroke(theme.border, lineWidth: 4.5)
                if snapshot.hasData && hasCacheHit {
                    Circle()
                        .trim(from: 0, to: CGFloat(hit))
                        .stroke(
                            AngularGradient(
                                colors: [theme.accent, theme.accentBright, theme.violet],
                                center: .center,
                                startAngle: .degrees(0),
                                endAngle: .degrees(360)
                            ),
                            style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                }
                VStack(spacing: 0) {
                    if snapshot.hasData {
                        if hasCacheHit {
                            Text(WidgetFormat.percent(snapshot.todayCacheHitRate))
                                .font(.system(size: side * 0.24, weight: .heavy).monospacedDigit())
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .widgetAccentable()
                            Text("命中")
                                .font(.system(size: side * 0.12, weight: .semibold))
                                .foregroundStyle(theme.secondary)
                        } else {
                            Text(WidgetFormat.compact(snapshot.todayTokens))
                                .font(.system(size: side * 0.22, weight: .heavy).monospacedDigit())
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.55)
                                .widgetAccentable()
                            Text("tokens")
                                .font(.system(size: side * 0.12, weight: .semibold))
                                .foregroundStyle(theme.secondary)
                        }
                    } else {
                        Text("—")
                            .font(.system(size: side * 0.30, weight: .heavy))
                            .foregroundStyle(theme.ink)
                            .widgetAccentable()
                        Text("未同步")
                            .font(.system(size: side * 0.12, weight: .semibold))
                            .foregroundStyle(theme.secondary)
                    }
                }
                .padding(side * 0.17)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// accessoryRectangular: line 1 = today's total tokens and estimated cost,
/// line 2 = Top 1 model (with its token count when available).
private struct AccessoryRectangularWidgetView: View {
    let snapshot: TokenPulseSnapshot
    let theme: WidgetTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Circle()
                    .fill(theme.accent)
                    .frame(width: 5, height: 5)
                Text("TOKEN PULSE · 今日")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
            }
            if snapshot.hasData {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(WidgetFormat.compact(snapshot.todayTokens))
                        .font(.system(size: 16, weight: .heavy).monospacedDigit())
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .widgetAccentable()
                    Text("tokens · \(WidgetFormat.usd(snapshot.todayCostUsd))")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(theme.accentBright)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .widgetAccentable()
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("Top 1")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(theme.accentBright)
                        .lineLimit(1)
                        .widgetAccentable()
                    Text(snapshot.topModelName ?? "暂无模型数据")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    if let tokens = snapshot.topModelTokens {
                        Text(WidgetFormat.compact(tokens))
                            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.secondary)
                            .lineLimit(1)
                    }
                }
            } else {
                Text("尚未同步")
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(theme.ink)
                    .widgetAccentable()
                Text("打开 TokenPulse 刷新概览")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 2)
    }
}

// MARK: - Widget configuration

struct TokenPulseWidget: Widget {
    private var base: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetConstants.kind, provider: TokenPulseProvider()) { entry in
            TokenPulseEntryView(entry: entry)
        }
        .configurationDisplayName("TokenPulse 今日用量")
        .description("今日 Token 消耗、估算成本、Cache 命中率与 Top 模型；支持主屏幕、锁屏与 StandBy。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryRectangular
        ])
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

#Preview("Lock Screen Circular", as: .accessoryCircular) {
    TokenPulseEntryView(entry: TokenPulseEntry(date: Date(), snapshot: .placeholder))
}

#Preview("Lock Screen Rectangular", as: .accessoryRectangular) {
    TokenPulseEntryView(entry: TokenPulseEntry(date: Date(), snapshot: .placeholder))
}
