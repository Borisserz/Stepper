//
//  RecordWorkoutView.swift
//  Stepper
//
//  Full-screen live GPS workout recorder in Daylight/OLED Kinetic Coral.
//  Renders multi-segment polylines across pause/resume intervals, respects
//  user distance units, and adapts cleanly to iPhone & iPad.
//

import CoreLocation
import MapKit
import SwiftData
import SwiftUI

struct RecordWorkoutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(WorkoutRecorder.self) private var recorder
    @Environment(SettingsStore.self) private var settings
    @Environment(LocationManager.self) private var locManager

    @State private var selectedActivity: ActivityType
    private let autoStart: Bool
    private let returnModeOnIdleDismiss: LocationManager.TrackingMode
    @State private var didAutoStart = false
    @State private var cameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var isSatelliteMode = false
    @State private var autoFollowCamera = true
    @State private var showDiscardConfirm = false
    @State private var showFinishConfirm = false
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var showSaveError = false
    @State private var shouldDismissAfterSaveError = false

    init(
        initialActivity: ActivityType = .walk,
        autoStart: Bool = false,
        returnModeOnIdleDismiss: LocationManager.TrackingMode = .idle
    ) {
        _selectedActivity = State(initialValue: initialActivity)
        self.autoStart = autoStart
        self.returnModeOnIdleDismiss = returnModeOnIdleDismiss
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        ZStack {
            p.canvas.ignoresSafeArea()
            mapBackground

            VStack(spacing: 0) {
                topBar(palette: p)

                Spacer()

                VStack(spacing: 14) {
                    statsCard(palette: p)
                    controls(palette: p)
                }
                .frame(maxWidth: horizontalSizeClass == .regular ? 540 : .infinity)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .onAppear {
            #if DEBUG
            if AppRouter.debugLaunchRoute != nil { return }
            #endif
            locManager.requestAuth()
            if autoStart && !didAutoStart && recorder.state == .idle {
                didAutoStart = true
                recorder.start(activity: selectedActivity, in: modelContext)
            } else if recorder.state == .idle {
                locManager.setMode(.mapPreview)
            }
        }
        .onDisappear {
            if recorder.state == .idle {
                locManager.setMode(returnModeOnIdleDismiss)
            }
        }
        .onChange(of: locManager.location) { _, newLocation in
            guard autoFollowCamera, recorder.state == .recording, let coord = newLocation?.coordinate else { return }
            cameraPosition = .camera(MapCamera(centerCoordinate: coord, distance: 520, heading: 0, pitch: 35))
        }
        .alert(Text("workout.record.discard.title"), isPresented: $showDiscardConfirm) {
            Button(role: .cancel) { } label: { Text("common.cancel") }
            Button(role: .destructive) {
                recorder.discard(in: modelContext)
                dismiss()
            } label: { Text("workout.record.discard.confirm") }
        } message: {
            Text("workout.record.discard.message")
        }
        .alert(Text("workout.record.error.title"), isPresented: $showSaveError) {
            Button(role: .cancel) {
                saveError = nil
                if shouldDismissAfterSaveError {
                    shouldDismissAfterSaveError = false
                    dismiss()
                }
            } label: { Text("common.ok") }
        } message: {
            Text(saveError ?? "")
        }
        .alert(Text("workout.record.finish.title"), isPresented: $showFinishConfirm) {
            Button(role: .cancel) { } label: { Text("common.cancel") }
            Button {
                Task { await finishRecording() }
            } label: { Text("workout.record.finish.confirm") }
        } message: {
            Text("workout.record.finish.message")
        }
    }

    // MARK: - Map Background

    private var mapBackground: some View {
        Map(position: $cameraPosition) {
            UserAnnotation()
            ForEach(Array(recorder.routeSegments.enumerated()), id: \.offset) { _, segment in
                if segment.count >= 2 {
                    MapPolyline(coordinates: segment)
                        .stroke(
                            StepperPalette.coral,
                            style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
                        )
                }
            }
        }
        .mapStyle(
            isSatelliteMode
                ? .imagery(elevation: .realistic)
                : .standard(elevation: .realistic, pointsOfInterest: .all)
        )
        .ignoresSafeArea()
    }

    // MARK: - Top Bar

    private var gpsWarningKey: LocalizedStringKey? {
        if !locManager.isAuthorized {
            return "workout.record.gps.noAccess"
        }
        guard let loc = locManager.location else {
            return "workout.record.gps.searching"
        }
        if loc.horizontalAccuracy < 0 || loc.horizontalAccuracy > 35 {
            return "workout.record.gps.weak"
        }
        return nil
    }

    private func topBar(palette p: StepperPalette) -> some View {
        VStack(spacing: 8) {
            StepperGlassContainer(spacing: 10) {
                ZStack {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 8, height: 8)
                        Text(statusTitleKey)
                            .font(.subheadline.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(p.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .layoutPriority(1)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .stepperMapGlass(in: Capsule(), interactive: false)

                    HStack(spacing: 8) {
                        Button {
                            if recorder.state == .idle {
                                dismiss()
                            } else {
                                showDiscardConfirm = true
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.body.weight(.bold))
                                .foregroundStyle(p.primaryText)
                                .frame(width: 44, height: 44)
                                .stepperMapGlass(in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isSaving)
                        .accessibilityLabel(Text("common.close"))

                        Spacer(minLength: 4)

                        Button {
                            StepperHaptics.impact(.light)
                            isSatelliteMode.toggle()
                        } label: {
                            Text(isSatelliteMode ? "walk.mapStyle.standard" : "walk.mapStyle.satellite")
                                .font(.caption.weight(.heavy))
                                .fontDesign(.rounded)
                                .foregroundStyle(p.primaryText)
                                .padding(.horizontal, 10)
                                .frame(minWidth: 44, minHeight: 44)
                                .stepperMapGlass(in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("walk.mapStyle.toggle"))

                        Button {
                            StepperHaptics.impact(.light)
                            autoFollowCamera.toggle()
                            if autoFollowCamera {
                                if let coord = locManager.location?.coordinate {
                                    cameraPosition = .camera(MapCamera(centerCoordinate: coord, distance: 520, heading: 0, pitch: 35))
                                } else {
                                    cameraPosition = .userLocation(fallback: .automatic)
                                }
                            }
                        } label: {
                            Image(systemName: autoFollowCamera ? "location.fill" : "location")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(autoFollowCamera ? StepperPalette.wayfinderBlue : p.primaryText)
                                .frame(width: 44, height: 44)
                                .stepperMapGlass(in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("workout.record.autoFollow.accessibility"))
                        .accessibilityAddTraits(autoFollowCamera ? .isSelected : [])
                    }
                }
            }

            if let warningKey = gpsWarningKey {
                Button {
                    if locManager.authorizationStatus == .notDetermined {
                        locManager.requestAuth()
                    } else if !locManager.isAuthorized {
                        openAppSettings()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "antenna.radiowaves.left.and.right.slash")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(StepperPalette.amber)
                        Text(warningKey)
                            .font(.caption.weight(.semibold))
                            .fontDesign(.rounded)
                            .foregroundStyle(p.primaryText)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .stepperMapGlass(in: Capsule(), interactive: !locManager.isAuthorized)
                }
                .buttonStyle(.plain)
                .disabled(locManager.isAuthorized)
            }
        }
        .padding(.top, 10)
    }

    private var statusColor: Color {
        switch recorder.state {
        case .idle: return StepperPalette.wayfinderBlue
        case .recording: return StepperPalette.emerald
        case .paused: return StepperPalette.amber
        }
    }

    private var statusTitleKey: LocalizedStringKey {
        switch recorder.state {
        case .idle: return "workout.record.title"
        case .recording: return "workout.record.status.recording"
        case .paused: return "workout.record.status.paused"
        }
    }

    // MARK: - Stats Card

    private func statsCard(palette p: StepperPalette) -> some View {
        VStack(spacing: 14) {
            Text(formatDuration(recorder.elapsedSeconds))
                .font(.largeTitle.weight(.black))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(p.primaryText)

            HStack(spacing: 12) {
                RecordStatBlock(
                    title: Text("workout.record.distance"),
                    value: LocalizedUnits.distance(
                        meters: recorder.distanceMeters,
                        unit: settings.distanceUnit,
                        locale: locale
                    ),
                    palette: p
                )
                RecordStatBlock(
                    title: Text("workout.record.pace"),
                    value: paceText,
                    palette: p
                )
                RecordStatBlock(
                    title: Text("workout.record.calories"),
                    value: LocalizedUnits.energy(
                        kcal: Int(recorder.caloriesKcal.rounded()),
                        locale: locale
                    ),
                    palette: p
                )
            }
        }
        .frame(maxWidth: .infinity)
        .stepperCard(cornerRadius: 26, padding: 18)
    }

    private var paceText: String {
        LocalizedUnits.pace(
            secondsPerKm: recorder.paceSecPerKm,
            unit: settings.distanceUnit,
            locale: locale
        )
    }

    // MARK: - Controls

    private func controls(palette p: StepperPalette) -> some View {
        VStack(spacing: 12) {
            if recorder.state == .idle {
                activityPicker(palette: p)
            }

            HStack(spacing: 12) {
                switch recorder.state {
                case .idle:
                    primaryButton(titleKey: "workout.record.start", color: StepperPalette.coralFill) {
                        recorder.start(activity: selectedActivity, in: modelContext)
                    }
                case .recording:
                    secondaryButton(titleKey: "workout.record.pause", palette: p) {
                        recorder.pause()
                    }
                    .disabled(isSaving)
                    primaryButton(
                        titleKey: "workout.record.finish",
                        color: StepperPalette.coralFill,
                        isLoading: isSaving
                    ) {
                        showFinishConfirm = true
                    }
                    .disabled(isSaving)
                case .paused:
                    secondaryButton(titleKey: "workout.record.resume", palette: p) {
                        recorder.resume()
                    }
                    .disabled(isSaving)
                    primaryButton(
                        titleKey: "workout.record.finish",
                        color: StepperPalette.coralFill,
                        isLoading: isSaving
                    ) {
                        showFinishConfirm = true
                    }
                    .disabled(isSaving)
                }
            }
        }
    }

    @ViewBuilder
    private func activityPicker(palette p: StepperPalette) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                ForEach(ActivityType.allCases) { type in
                    activityChoiceButton(type: type, palette: p)
                }
            }
        } else {
            HStack(spacing: 8) {
                ForEach(ActivityType.allCases) { type in
                    activityChoiceButton(type: type, palette: p)
                }
            }
        }
    }

    private func activityChoiceButton(type: ActivityType, palette p: StepperPalette) -> some View {
        let isSelected = (selectedActivity == type)
        return Button {
            StepperHaptics.selection()
            selectedActivity = type
        } label: {
            VStack(spacing: 6) {
                Image(systemName: type.icon)
                    .font(.title3.weight(.semibold))
                Text(type.localizedTitleKey)
                    .font(.caption.weight(.bold))
                    .fontDesign(.rounded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(isSelected ? .white : p.primaryText)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 58)
            .background(
                isSelected ? StepperPalette.coralFill : p.cardSurface,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isSelected ? Color.clear : p.cardBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func primaryButton(
        titleKey: LocalizedStringKey,
        color: Color,
        isLoading: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            StepperHaptics.impact(.heavy)
            action()
        } label: {
            Group {
                if isLoading {
                    ProgressView()
                        .tint(.white)
                } else {
                    Text(titleKey)
                        .font(.headline.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 54)
            .background(color, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func secondaryButton(
        titleKey: LocalizedStringKey,
        palette p: StepperPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            StepperHaptics.impact(.medium)
            action()
        } label: {
            Text(titleKey)
                .font(.headline.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(p.primaryText)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 54)
                .background(p.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(p.cardBorder, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func finishRecording() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        recorder.lastError = nil
        shouldDismissAfterSaveError = false
        let saved = await recorder.stop(savingTo: modelContext)
        if let err = recorder.lastError {
            if saved != nil {
                shouldDismissAfterSaveError = true
                saveError = LocalizedUnits.localizedFormat(
                    "workout.record.savedLocalHealthFailed %@",
                    locale: locale,
                    arguments: [err]
                )
            } else {
                saveError = err
            }
            showSaveError = true
            return
        }
        dismiss()
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

private struct RecordStatBlock: View {
    let title: Text
    let value: String
    let palette: StepperPalette

    var body: some View {
        VStack(spacing: 4) {
            title
                .font(.caption.weight(.semibold))
                .fontDesign(.rounded)
                .foregroundStyle(palette.secondaryText)
            Text(value)
                .font(.headline.weight(.heavy))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(palette.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
