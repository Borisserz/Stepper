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
            : (StepperWidgetSnapshot.load(for: now) ?? .placeholder(for: now))
        completion(WatchStepsEntry(date: now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchStepsEntry>) -> Void) {
        let now = Date()
        let current = StepperWidgetSnapshot.load(for: now) ?? .placeholder(for: now)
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
    let entry: WatchStepsEntry

    private let accent = Color(red: 1.0, green: 0.37, blue: 0.25)

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: entry.snapshot.progress) {
                Image(systemName: "figure.walk")
            } currentValueLabel: {
                Text(entry.snapshot.compactStepsLabel)
                    .font(.caption2.weight(.semibold).monospacedDigit())
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(accent)

        case .accessoryCorner:
            Text(entry.snapshot.compactStepsLabel)
                .font(.headline.monospacedDigit())
                .widgetCurvesContent()
                .widgetLabel {
                    Gauge(value: entry.snapshot.progress) {
                        Text("Steps")
                    }
                    .tint(accent)
                }

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: "figure.walk")
                        .foregroundStyle(accent)
                    Text("\(entry.snapshot.todaySteps) steps")
                        .font(.headline.monospacedDigit())
                }
                ProgressView(value: entry.snapshot.progress)
                    .tint(accent)
                Text("\(entry.snapshot.completionPercent)% · \(entry.snapshot.streakDays)d streak")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

        case .accessoryInline:
            Label("\(entry.snapshot.compactStepsLabel) steps", systemImage: "figure.walk")

        default:
            Text(entry.snapshot.compactStepsLabel)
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
        .configurationDisplayName("Stepper Steps")
        .description("Track your daily steps and streak right on your watch face.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryCorner,
            .accessoryRectangular,
            .accessoryInline
        ])
    }
}
