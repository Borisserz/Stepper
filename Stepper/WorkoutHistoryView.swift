//
//  WorkoutHistoryView.swift
//  Stepper
//
//  Lists every persisted `WorkoutSession`, newest first, with a lightweight
//  multi-segment polyline thumbnail per row. Unified Daylight/OLED Kinetic Coral
//  styling for iPhone & iPad.
//

import MapKit
import SwiftData
import SwiftUI

struct WorkoutHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(SettingsStore.self) private var settings

    @Query(
        filter: #Predicate<WorkoutSession> { !$0.isInProgress },
        sort: \WorkoutSession.startedAt,
        order: .reverse
    ) private var sessions: [WorkoutSession]

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                if sessions.isEmpty {
                    ContentUnavailableView {
                        Label("workout.history.empty.title", systemImage: "figure.walk.motion")
                    } description: {
                        Text("workout.history.empty.subtitle")
                    }
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 12) {
                            ForEach(sessions) { session in
                                NavigationLink(value: session.id) {
                                    WorkoutRow(session: session)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }
            }
            .navigationTitle(Text("workout.history.title"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                if let session = sessions.first(where: { $0.id == id }) {
                    WorkoutDetailView(session: session)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(StepperPalette.coral)
                }
            }
        }
    }
}

struct WorkoutRow: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(SettingsStore.self) private var settings
    let session: WorkoutSession

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        let segments = session.routeSegments

        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(p.subtleSurface)
                if segments.contains(where: { $0.count >= 2 }) {
                    RoutePreviewShape(segments: segments)
                        .stroke(
                            StepperPalette.coral,
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                        )
                        .padding(10)
                } else {
                    Image(systemName: session.activityType.icon)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(StepperPalette.coral)
                }
            }
            .frame(width: 60, height: 60)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(session.title)
                    .font(.headline.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                    .lineLimit(1)

                HStack(spacing: 12) {
                    Label(
                        LocalizedUnits.distance(
                            meters: session.distanceMeters,
                            unit: settings.distanceUnit,
                            locale: locale
                        ),
                        systemImage: "ruler"
                    )
                    Label(LocalizedUnits.duration(seconds: session.elapsedSeconds, locale: locale), systemImage: "clock")
                }
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(p.secondaryText)

                Text(session.startedAt, format: .dateTime.day().month().hour().minute().locale(locale))
                    .font(.caption)
                    .foregroundStyle(p.secondaryText)
            }

            Spacer(minLength: 4)

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(p.secondaryText)
        }
        .stepperCard(cornerRadius: 20, padding: 12)
    }
}

struct WorkoutDetailView: View {
    let session: WorkoutSession

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var modelContext
    @Environment(SettingsStore.self) private var settings
    @Environment(HealthKitManager.self) private var health
    @Environment(EcosystemSyncManager.self) private var ecosystemSync
    @Environment(FirestoreSyncService.self) private var firestoreSync

    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var showDeleteConfirm = false
    @State private var deleteErrorMessage: String?

    var body: some View {
        if session.isDeleted {
            EmptyView()
        } else {
            detailContent
        }
    }

    private var detailContent: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        let hasRoute = session.routeSegments.contains { !$0.isEmpty }

        return Group {
            if hasRoute {
                map(palette: p)
            } else {
                emptyRouteBackground(palette: p)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            summaryCard(palette: p)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
        }
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel(Text("workout.detail.delete.title"))
            }
        }
        .alert(Text("workout.detail.delete.title"), isPresented: $showDeleteConfirm) {
            Button(role: .cancel) { } label: { Text("common.cancel") }
            Button(role: .destructive) {
                StepperHaptics.notification(.warning)
                let sessionID = session.id
                let affectedStart = session.startedAt
                let affectedEnd = session.endedAt
                let workoutUUID = session.healthKitWorkoutUUID
                let energyUUID = session.healthKitEnergySampleUUID
                let distanceUUID = session.healthKitDistanceSampleUUID
                let activity = session.activityType

                modelContext.delete(session)
                do {
                    try modelContext.save()
                } catch {
                    modelContext.rollback()
                    deleteErrorMessage = error.localizedDescription
                    return
                }
                ecosystemSync.recomputeStepperDailyWorkouts(
                    from: affectedStart,
                    to: affectedEnd,
                    in: modelContext
                )

                let context = modelContext
                let healthRef = health
                let firestoreRef = firestoreSync
                Task {
                    await healthRef.deleteWorkoutAndSamples(
                        workoutUUID: workoutUUID,
                        energySampleUUID: energyUUID,
                        distanceSampleUUID: distanceUUID,
                        activity: activity
                    )
                    await healthRef.refreshAll(context: context)
                    await firestoreRef.delete(sessionID: sessionID)
                }

                dismiss()
            } label: { Text("workout.detail.delete.confirm") }
        } message: {
            Text("workout.detail.delete.message")
        }
        .alert(
            Text("workout.record.error.title"),
            isPresented: Binding(
                get: { deleteErrorMessage != nil },
                set: { if !$0 { deleteErrorMessage = nil } }
            )
        ) {
            Button(role: .cancel) { deleteErrorMessage = nil } label: { Text("common.ok") }
        } message: {
            if let deleteErrorMessage {
                Text(deleteErrorMessage)
            }
        }
        .onAppear { fitCamera() }
    }

    private func emptyRouteBackground(palette p: StepperPalette) -> some View {
        ZStack {
            p.canvas.ignoresSafeArea()
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(StepperPalette.wayfinderBlue.opacity(colorScheme == .dark ? 0.20 : 0.12))
                        .frame(width: 72, height: 72)
                    Image(systemName: "map.slash")
                        .font(.title.weight(.semibold))
                        .foregroundStyle(StepperPalette.wayfinderBlue)
                }
                .accessibilityHidden(true)

                Text("workout.detail.noRoute.title")
                    .font(.headline.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)

                Text("workout.detail.noRoute.subtitle")
                    .font(.footnote)
                    .foregroundStyle(p.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            .padding(.vertical, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func map(palette p: StepperPalette) -> some View {
        let segments = session.routeSegments
        let allCoords = segments.flatMap { $0 }

        return ZStack(alignment: .topLeading) {
            Map(position: $cameraPosition, interactionModes: .all) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    if segment.count >= 2 {
                        MapPolyline(coordinates: segment)
                            .stroke(
                                StepperPalette.coral,
                                style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
                            )
                    }
                }
                if let start = allCoords.first {
                    Annotation("", coordinate: start) {
                        Circle()
                            .fill(StepperPalette.emerald)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                            .accessibilityLabel(Text("workout.detail.legend.start"))
                    }
                }
                if let end = allCoords.last, allCoords.count > 1 {
                    Annotation("", coordinate: end) {
                        Circle()
                            .fill(StepperPalette.coral)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                            .accessibilityLabel(Text("workout.detail.legend.finish"))
                    }
                }
            }
            .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .all))
            .ignoresSafeArea(edges: .bottom)

            if !allCoords.isEmpty {
                HStack(spacing: 12) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(StepperPalette.emerald)
                            .frame(width: 9, height: 9)
                        Text("workout.detail.legend.start")
                            .font(.caption.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(p.primaryText)
                    }
                    if allCoords.count > 1 {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(StepperPalette.coral)
                                .frame(width: 9, height: 9)
                            Text("workout.detail.legend.finish")
                                .font(.caption.weight(.bold))
                                .fontDesign(.rounded)
                                .foregroundStyle(p.primaryText)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .stepperMapGlass(in: Capsule(), interactive: false)
                .padding(.top, 12)
                .padding(.leading, 16)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func summaryCard(palette p: StepperPalette) -> some View {
        let formattedStart = session.startedAt.formatted(
            Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
        )

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Label(session.activityType.localizedTitleKey, systemImage: session.activityType.icon)
                    .font(.caption.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(StepperPalette.coralFill, in: Capsule())

                Spacer(minLength: 4)

                Text(formattedStart)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(p.secondaryText)
            }

            HStack(spacing: 12) {
                stat(
                    title: "workout.record.distance",
                    value: LocalizedUnits.distance(
                        meters: session.distanceMeters,
                        unit: settings.distanceUnit,
                        locale: locale
                    ),
                    palette: p
                )
                stat(
                    title: "workout.record.duration",
                    value: formatDuration(session.elapsedSeconds),
                    palette: p
                )
                stat(
                    title: "workout.record.calories",
                    value: LocalizedUnits.energy(
                        kcal: Int(session.caloriesKcal.rounded()),
                        locale: locale
                    ),
                    palette: p
                )
            }

            Divider()

            HStack(spacing: 12) {
                stat(
                    title: "workout.detail.avgPace",
                    value: LocalizedUnits.pace(
                        secondsPerKm: session.avgPaceSecPerKm,
                        unit: settings.distanceUnit,
                        locale: locale
                    ),
                    palette: p
                )
                stat(
                    title: "workout.detail.elevationGain",
                    value: LocalizedUnits.elevation(
                        meters: session.elevationGainMeters,
                        unit: settings.distanceUnit,
                        locale: locale
                    ),
                    palette: p
                )
            }
        }
        .stepperCard(cornerRadius: 24, padding: 16)
        .padding(16)
    }

    private func stat(
        title: LocalizedStringKey,
        value: String,
        palette p: StepperPalette
    ) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .fontDesign(.rounded)
                .foregroundStyle(p.secondaryText)
            Text(value)
                .font(.headline.weight(.heavy))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(p.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    private func fitCamera() {
        let coords = session.routeSegments.flatMap { $0 }
        guard !coords.isEmpty else { return }
        let lats = coords.map(\.latitude)
        let lons = coords.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return }
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.4, 0.005),
            longitudeDelta: max((maxLon - minLon) * 1.4, 0.005)
        )
        cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}

/// Draws multi-segment normalized lat/lon polylines inside the available rect
/// without connecting across pause/resume breaks.
struct RoutePreviewShape: Shape {
    let segments: [[CLLocationCoordinate2D]]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let allCoords = segments.flatMap { $0 }
        guard allCoords.count >= 2 else { return path }

        let lats = allCoords.map(\.latitude)
        let lons = allCoords.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return path }
        let dLat = max(maxLat - minLat, 1e-6)
        let dLon = max(maxLon - minLon, 1e-6)

        for segment in segments where segment.count >= 2 {
            for (idx, coord) in segment.enumerated() {
                let x = CGFloat((coord.longitude - minLon) / dLon) * rect.width
                let y = rect.height - CGFloat((coord.latitude - minLat) / dLat) * rect.height
                let point = CGPoint(x: x, y: y)
                if idx == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
        }
        return path
    }
}
