//
//  StepsRingWidget.swift
//  StepperWidgetsExtension
//
//  Configurable WidgetKit Step Ring widget supporting:
//  - `.systemSmall` (Kinetic Coral step ring, % goal, streak)
//  - `.systemMedium` (step ring + 7-day mini bars + optional read-only WorkoutTracker gym kcal/water line)
//  - `.accessoryCircular`, `.accessoryRectangular`, `.accessoryInline` (Lock Screen / StandBy)
//  - Automatic midnight rollover timeline entry + `.vibrant`/`.accented` legibility
//

import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Widget Configuration Intent

struct StepperWidgetConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource {
        LocalizedStringResource("widget.config.title", defaultValue: "Steps Ring Options")
    }
    static var description: IntentDescription {
        IntentDescription(
            LocalizedStringResource(
                "widget.config.description",
                defaultValue: "Choose whether to display gym calories and water from your connected fitness apps."
            )
        )
    }

    @Parameter(
        title: LocalizedStringResource("widget.config.showEcosystem", defaultValue: "Show Gym & Water Summary"),
        default: true
    )
    var showEcosystemSummary: Bool

    init() {
        self.showEcosystemSummary = true
    }

    init(showEcosystemSummary: Bool) {
        self.showEcosystemSummary = showEcosystemSummary
    }
}

// MARK: - Timeline Entry

nonisolated struct StepsRingEntry: TimelineEntry, Sendable {
    let date: Date
    let snapshot: StepperWidgetSnapshot
    let ecosystem: EcosystemReadSnapshot
    let showEcosystemSummary: Bool
    let isPlaceholder: Bool
}

// MARK: - Timeline Provider

nonisolated struct StepsRingTimelineProvider: AppIntentTimelineProvider {
    typealias Entry = StepsRingEntry
    typealias Intent = StepperWidgetConfigIntent

    func placeholder(in context: Context) -> StepsRingEntry {
        StepsRingEntry(
            date: Date(),
            snapshot: .placeholder(),
            ecosystem: .empty,
            showEcosystemSummary: true,
            isPlaceholder: true
        )
    }

    func snapshot(for configuration: StepperWidgetConfigIntent, in context: Context) async -> StepsRingEntry {
        if context.isPreview {
            return placeholder(in: context)
        }
        let now = Date()
        let snapshot = StepperWidgetSnapshot.load(for: now) ?? .empty(for: now)
        let ecosystem = configuration.showEcosystemSummary
            ? EcosystemReadHelper.readTodaySummary(for: now)
            : .empty
        return StepsRingEntry(
            date: now,
            snapshot: snapshot,
            ecosystem: ecosystem,
            showEcosystemSummary: configuration.showEcosystemSummary,
            isPlaceholder: false
        )
    }

    func timeline(for configuration: StepperWidgetConfigIntent, in context: Context) async -> Timeline<StepsRingEntry> {
        let now = Date()
        let snapshot = StepperWidgetSnapshot.load(for: now) ?? .empty(for: now)
        let ecosystem = configuration.showEcosystemSummary
            ? EcosystemReadHelper.readTodaySummary(for: now)
            : .empty

        let currentEntry = StepsRingEntry(
            date: now,
            snapshot: snapshot,
            ecosystem: ecosystem,
            showEcosystemSummary: configuration.showEcosystemSummary,
            isPlaceholder: false
        )

        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let nextMidnight = cal.date(byAdding: .day, value: 1, to: todayStart)
            ?? now.addingTimeInterval(3600)

        let midnightEntry = StepsRingEntry(
            date: nextMidnight,
            snapshot: snapshot.rolledOver(to: nextMidnight),
            ecosystem: .empty,
            showEcosystemSummary: configuration.showEcosystemSummary,
            isPlaceholder: false
        )

        let thirtyMinLater = now.addingTimeInterval(30 * 60)
        let refreshDate = min(thirtyMinLater, nextMidnight)

        return Timeline(entries: [currentEntry, midnightEntry], policy: .after(refreshDate))
    }
}

// MARK: - Widget Definition

struct StepsRingWidget: Widget {
    let kind: String = StepperSharedConstants.stepsWidgetKind

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: StepperWidgetConfigIntent.self,
            provider: StepsRingTimelineProvider()
        ) { entry in
            StepsRingWidgetView(entry: entry)
        }
        .configurationDisplayName(Text("widget.steps.displayName"))
        .description(Text("widget.steps.description"))
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}

// MARK: - Widget Palette

private enum WidgetTheme {
    static let coral = Color(red: 1.00, green: 0.34, blue: 0.20)
    static let coralTextLight = Color(red: 0xC7 / 255.0, green: 0x36 / 255.0, blue: 0x0E / 255.0)
    static let coralGlow = Color(red: 1.00, green: 0.50, blue: 0.28)
    static let emerald = Color(red: 0.14, green: 0.74, blue: 0.48)
    static let wayfinderBlue = Color(red: 0.18, green: 0.52, blue: 0.96)
    static let daylightCanvas = Color(red: 0.985, green: 0.980, blue: 0.968)
    static let oledCanvas = Color(red: 0.055, green: 0.060, blue: 0.075)
}

// MARK: - iOS 26 CarPlay / StandBy Simplified Detail Reader

@available(iOS 26.0, *)
private struct WidgetLevelOfDetailReader<Content: View>: View {
    @Environment(\.levelOfDetail) private var levelOfDetail
    let content: (Bool) -> Content

    var body: some View {
        content(levelOfDetail == .simplified)
    }
}

// MARK: - Adaptive Widget View

struct StepsRingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsContainerBackground
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale

    let entry: StepsRingEntry

    private var isFullColor: Bool {
        renderingMode == .fullColor
    }

    private var accentColor: Color {
        guard isFullColor else { return .primary }
        return colorScheme == .dark ? WidgetTheme.coral : WidgetTheme.coralTextLight
    }

    private var primaryInk: Color {
        guard isFullColor else { return .primary }
        return colorScheme == .dark ? .white : Color(red: 0.10, green: 0.11, blue: 0.14)
    }

    private var secondaryInk: Color {
        guard isFullColor else { return .secondary }
        return colorScheme == .dark ? Color.white.opacity(0.66) : Color(red: 0.38, green: 0.40, blue: 0.45)
    }

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                WidgetLevelOfDetailReader { isSimplified in
                    widgetContent(isGlanceable: !showsContainerBackground || isSimplified)
                }
            } else {
                widgetContent(isGlanceable: !showsContainerBackground)
            }
        }
        .widgetURL(StepperDeepLink.today.url)
        .containerBackground(for: .widget) {
            widgetBackground
        }
    }

    @ViewBuilder
    private func widgetContent(isGlanceable: Bool) -> some View {
        switch family {
        case .systemSmall:
            smallView(isGlanceable: isGlanceable)
        case .systemMedium:
            mediumView(isGlanceable: isGlanceable)
        case .accessoryCircular:
            accessoryCircularView
        case .accessoryRectangular:
            accessoryRectangularView
        case .accessoryInline:
            accessoryInlineView
        default:
            smallView(isGlanceable: isGlanceable)
        }
    }

    @ViewBuilder
    private var widgetBackground: some View {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline:
            Color.clear
        default:
            if isFullColor {
                colorScheme == .dark ? WidgetTheme.oledCanvas : WidgetTheme.daylightCanvas
            } else {
                Color.clear
            }
        }
    }

    // MARK: - Small Home Screen / StandBy / CarPlay Widget

    private func smallView(isGlanceable: Bool) -> some View {
        let ringSize: CGFloat = isGlanceable ? 106 : 92
        let strokeWidth: CGFloat = isGlanceable ? 11 : 9

        return VStack(spacing: isGlanceable ? 6 : 8) {
            if !isGlanceable {
                HStack {
                    Label {
                        Text("STEPPER")
                            .font(.caption2.weight(.heavy))
                            .fontDesign(.rounded)
                            .foregroundStyle(accentColor)
                    } icon: {
                        Image(systemName: "figure.walk")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(accentColor)
                    }
                    .widgetAccentable()

                    Spacer()

                    if entry.snapshot.streakDays > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "flame.fill")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(isFullColor ? WidgetTheme.coral : .primary)
                            Text("\(entry.snapshot.streakDays)")
                                .font(.caption2.weight(.bold))
                                .fontDesign(.rounded)
                                .monospacedDigit()
                                .foregroundStyle(primaryInk)
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            ZStack {
                Circle()
                    .stroke(
                        isFullColor
                            ? (colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08))
                            : Color.primary.opacity(0.18),
                        lineWidth: strokeWidth
                    )

                if entry.snapshot.progress > 0 {
                    Circle()
                        .trim(from: 0, to: entry.snapshot.progress)
                        .stroke(
                            isFullColor
                                ? AnyShapeStyle(LinearGradient(
                                    colors: [WidgetTheme.coral, WidgetTheme.coralGlow],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ))
                                : AnyShapeStyle(Color.primary),
                            style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                }

                VStack(spacing: 1) {
                    Text(entry.snapshot.todaySteps.formatted(.number.grouping(.automatic).locale(locale)))
                        .font((isGlanceable ? Font.title2 : Font.title3).weight(.heavy))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(primaryInk)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)

                    Text("\(entry.snapshot.completionPercent)%")
                        .font((isGlanceable ? Font.caption : Font.caption2).weight(.bold))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(accentColor)
                }
                .padding(.horizontal, 10)
            }
            .frame(width: ringSize, height: ringSize)

            Spacer(minLength: 0)

            Text("\(entry.snapshot.formattedDistance(locale: locale)) · \(entry.snapshot.formattedActiveCalories(locale: locale))")
                .font((isGlanceable ? Font.caption : Font.caption2).weight(.semibold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    // MARK: - Medium Home Screen / StandBy / CarPlay Widget

    private func mediumView(isGlanceable: Bool) -> some View {
        let ringSize: CGFloat = isGlanceable ? 64 : 58
        let strokeWidth: CGFloat = isGlanceable ? 8.5 : 7

        return HStack(spacing: 14) {
            // Left: Step Ring + Today Readout
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "figure.walk")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(accentColor)
                    Text("STEPPER")
                        .font(.caption2.weight(.heavy))
                        .fontDesign(.rounded)
                        .foregroundStyle(accentColor)
                }
                .widgetAccentable()

                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .stroke(
                                isFullColor
                                    ? (colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08))
                                    : Color.primary.opacity(0.18),
                                lineWidth: strokeWidth
                            )
                        if entry.snapshot.progress > 0 {
                            Circle()
                                .trim(from: 0, to: entry.snapshot.progress)
                                .stroke(
                                    isFullColor
                                        ? AnyShapeStyle(LinearGradient(
                                            colors: [WidgetTheme.coral, WidgetTheme.coralGlow],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ))
                                        : AnyShapeStyle(Color.primary),
                                    style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .widgetAccentable()
                        }
                        Text("\(entry.snapshot.completionPercent)%")
                            .font(.caption2.weight(.heavy))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .foregroundStyle(primaryInk)
                    }
                    .frame(width: ringSize, height: ringSize)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.snapshot.todaySteps.formatted(.number.grouping(.automatic).locale(locale)))
                            .font((isGlanceable ? Font.title2 : Font.title3).weight(.heavy))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .foregroundStyle(primaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)

                        Text("widget.steps.goalOf \(entry.snapshot.stepGoal.formatted(.number.grouping(.automatic).locale(locale)))")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)

                        if entry.snapshot.streakDays > 0 {
                            HStack(spacing: 3) {
                                Image(systemName: "flame.fill")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(isFullColor ? WidgetTheme.coral : .primary)
                                Text("widget.steps.streakShort \(entry.snapshot.streakDays)")
                                    .font(.caption2.weight(.bold))
                                    .fontDesign(.rounded)
                                    .foregroundStyle(secondaryInk)
                            }
                        }
                    }
                }

                Spacer(minLength: 0)

                Text("\(entry.snapshot.formattedDistance(locale: locale)) · \(entry.snapshot.formattedActiveCalories(locale: locale))")
                    .font((isGlanceable ? Font.caption : Font.caption2).weight(.semibold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Right: 7-Day Mini Bars + Optional Read-Only Ecosystem Summary
            VStack(alignment: .leading, spacing: 6) {
                Text("widget.steps.last7Days")
                    .font(.caption2.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(secondaryInk)

                sevenDayBars
                    .frame(maxHeight: .infinity)

                if entry.showEcosystemSummary && entry.ecosystem.hasAnyData {
                    ecosystemSummaryLine
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sevenDayBars: some View {
        let points = normalizedSevenDays
        let maxSteps = max(entry.snapshot.stepGoal, points.map(\.steps).max() ?? 1)

        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(points.enumerated()), id: \.offset) { idx, point in
                let ratio = min(1.0, max(0.08, Double(point.steps) / Double(max(1, maxSteps))))
                let metGoal = point.steps >= entry.snapshot.stepGoal
                let isToday = (idx == points.count - 1)

                VStack(spacing: 3) {
                    GeometryReader { geo in
                        VStack {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(barFillColor(isToday: isToday, metGoal: metGoal, hasSteps: point.steps > 0))
                                .frame(height: max(5, geo.size.height * ratio))
                        }
                    }

                    Text(shortWeekdayLabel(for: point.dateKey))
                        .font(.caption2.weight(isToday ? .heavy : .medium))
                        .fontDesign(.rounded)
                        .foregroundStyle(isToday ? accentColor : secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private var ecosystemSummaryLine: some View {
        HStack(spacing: 8) {
            if entry.ecosystem.workoutTrackerCaloriesToday > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "dumbbell.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(isFullColor ? WidgetTheme.wayfinderBlue : .primary)
                    Text(
                        StepperSharedUnits.formattedEnergy(
                            kcal: entry.ecosystem.workoutTrackerCaloriesToday,
                            locale: locale
                        )
                    )
                    .font(.caption2.weight(.bold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                }
            }
            if let water = entry.ecosystem.sharedWaterLitersToday, water > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "drop.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(isFullColor ? WidgetTheme.emerald : .primary)
                    Text(StepperSharedUnits.formattedWater(liters: water, locale: locale))
                        .font(.caption2.weight(.bold))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            isFullColor
                ? (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                : Color.primary.opacity(0.10),
            in: Capsule()
        )
    }

    // MARK: - Lock Screen Accessory Widgets

    private var accessoryCircularView: some View {
        Gauge(value: entry.snapshot.progress, in: 0...1) {
            Image(systemName: "figure.walk")
        } currentValueLabel: {
            Text(entry.snapshot.compactStepsLabel(locale: locale))
                .font(.caption2.weight(.bold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.55)
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
    }

    private var accessoryRectangularView: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "figure.walk")
                    .font(.caption.weight(.bold))
                Text(entry.snapshot.todaySteps.formatted(.number.grouping(.automatic).locale(locale)))
                    .font(.headline.weight(.heavy))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                Spacer()
                Text("\(entry.snapshot.completionPercent)%")
                    .font(.caption.weight(.bold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
            }

            Gauge(value: entry.snapshot.progress, in: 0...1) {
                EmptyView()
            }
            .gaugeStyle(.accessoryLinear)
            .widgetAccentable()

            HStack {
                Text("widget.steps.goalOf \(entry.snapshot.stepGoal.formatted(.number.grouping(.automatic).locale(locale)))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if entry.snapshot.streakDays > 0 {
                    Label("\(entry.snapshot.streakDays)", systemImage: "flame.fill")
                        .font(.caption2.weight(.bold))
                }
            }
        }
    }

    private var accessoryInlineView: some View {
        Label {
            Text("\(entry.snapshot.todaySteps.formatted(.number.grouping(.automatic).locale(locale))) · \(entry.snapshot.completionPercent)%")
                .monospacedDigit()
        } icon: {
            Image(systemName: "figure.walk")
        }
    }

    // MARK: - Helpers

    private var normalizedSevenDays: [StepperWidgetSnapshot.DailyStepPoint] {
        if entry.snapshot.last7Days.count == 7 {
            return entry.snapshot.last7Days
        }
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: entry.date)
        let byKey = Dictionary(uniqueKeysWithValues: entry.snapshot.last7Days.map { ($0.dateKey, $0.steps) })
        return (0..<7).compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: offset - 6, to: todayStart) else { return nil }
            let key = EcosystemReadHelper.dateKey(for: day)
            let steps = (offset == 6) ? entry.snapshot.todaySteps : (byKey[key] ?? 0)
            return StepperWidgetSnapshot.DailyStepPoint(dateKey: key, steps: steps)
        }
    }

    private func barFillColor(isToday: Bool, metGoal: Bool, hasSteps: Bool) -> Color {
        guard isFullColor else {
            return isToday ? .primary : .primary.opacity(hasSteps ? 0.55 : 0.2)
        }
        if isToday { return WidgetTheme.coral }
        if metGoal { return WidgetTheme.emerald }
        if hasSteps { return WidgetTheme.coral.opacity(0.45) }
        return colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08)
    }

    private func shortWeekdayLabel(for dateKey: String) -> String {
        guard let date = EcosystemReadHelper.date(fromDateKey: dateKey) else { return "" }
        return StepperSharedUnits.shortWeekdaySymbol(for: date, locale: locale)
    }
}
