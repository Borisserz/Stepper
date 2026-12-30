//
//  StepperWatchComplications.swift
//  StepperWatch
//
//  WidgetKit watch face complications (`.accessoryCircular`, `.accessoryRectangular`,
//  `.accessoryCorner`, `.accessoryInline`) backed by `StepperWidgetSnapshot`.
//

import SwiftUI
import WidgetKit

nonisolated struct WatchStepsEntry: TimelineEntry {
    let date: Date
    let snapshot: StepperWidgetSnapshot
}

nonisolated struct WatchStepsTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchStepsEntry {
        WatchStepsEntry(date: Date(), snapshot: .placeholder())
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchStepsEntry) -> Void) {
        let now = Date()
        let snapshot = context.isPreview
            ? StepperWidgetSnapshot.placeholder(for: now)
            : (StepperWidgetSnapshot.load(for: now) ?? .empty(for: now))
        completion(WatchStepsEntry(date: now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchStepsEntry>) -> Void) {
        let now = Date()
        let current = StepperWidgetSnapshot.load(for: now) ?? .empty(for: now)
        var entries = [WatchStepsEntry(date: now, snapshot: current)]

        let cal = Calendar.current
        if let nextMidnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) {
            entries.append(WatchStepsEntry(date: nextMidnight, snapshot: current.rolledOver(to: nextMidnight)))
            completion(Timeline(entries: entries, policy: .after(nextMidnight)))
        } else {
            completion(Timeline(entries: entries, policy: .atEnd))
        }
    }
}

struct StepperWatchComplicationView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.locale) private var locale
    let entry: WatchStepsEntry

    private let accent = Color(red: 1.0, green: 0.37, blue: 0.25)

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: entry.snapshot.progress) {
                Image(systemName: "figure.walk")
            } currentValueLabel: {
                Text(entry.snapshot.compactStepsLabel(locale: locale))
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(accent)

        case .accessoryCorner:
            Text(entry.snapshot.compactStepsLabel(locale: locale))
                .font(.headline.monospacedDigit())
                .widgetCurvesContent()
                .widgetLabel {
                    Gauge(value: entry.snapshot.progress) {
                        Text("watch.complication.steps")
                    }
                    .tint(accent)
                }

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: "figure.walk")
                        .foregroundStyle(accent)
                    Text("watch.complication.stepsCount \(entry.snapshot.todaySteps)")
                        .font(.headline.monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                ProgressView(value: entry.snapshot.progress)
                    .tint(accent)
                if entry.snapshot.streakDays > 0 {
                    Text("watch.complication.progressStreak \(entry.snapshot.completionPercent) \(entry.snapshot.streakDays)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("watch.complication.progressOnly \(entry.snapshot.completionPercent)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

        case .accessoryInline:
            Label {
                if entry.snapshot.todaySteps >= 10_000 {
                    Text("watch.complication.inlineSteps \(entry.snapshot.compactStepsLabel(locale: locale))")
                } else {
                    Text("watch.complication.stepsCount \(entry.snapshot.todaySteps)")
                }
            } icon: {
                Image(systemName: "figure.walk")
            }

        default:
            Text(entry.snapshot.compactStepsLabel(locale: locale))
        }
    }
}

struct StepperWatchStepsComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: StepperSharedConstants.stepsWidgetKind,
            provider: WatchStepsTimelineProvider()
        ) { entry in
            StepperWatchComplicationView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(Text("watch.complication.displayName"))
        .description(Text("watch.complication.description"))
        .supportedFamilies([
            .accessoryCircular,
            .accessoryCorner,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}
