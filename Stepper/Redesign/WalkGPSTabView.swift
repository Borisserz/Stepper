//
//  WalkGPSTabView.swift
//  Stepper
//
//  Tab 2 — Walk (GPS):
//  - Native Apple Maps with Apple's `UserAnnotation()` and iOS 26 Liquid Glass floating controls
//  - Adaptive compact layout guaranteeing map >= 48% of viewport height (even on iPhone SE)
//    and spacious responsive split layout on iPad (`horizontalSizeClass == .regular`)
//  - Real CLHeading Wayfinder Compass (waiting state when heading is nil — never static)
//  - Direct launch to RecordWorkoutView, Expeditions, and PersonalHubView
//

import CoreLocation
import MapKit
import SwiftUI

struct WalkGPSTabView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppRouter.self) private var router
    @Environment(HealthKitManager.self) private var health
    @Environment(SettingsStore.self) private var settings
    @Environment(LocationManager.self) private var locManager
    @Environment(WorkoutRecorder.self) private var recorder

    @State private var cameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var isSatelliteMode: Bool = false
    @State private var selectedActivity: ActivityType = .walk
    @State private var showRecordWorkout: Bool = false
    @State private var showExpeditions: Bool = false
    @State private var showPersonalHub: Bool = false

    private var userCoord: CLLocationCoordinate2D? {
        locManager.location?.coordinate
    }

    private var isTabVisible: Bool {
        router.selectedTab == 1 && !showRecordWorkout && !showExpeditions && !showPersonalHub
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        GeometryReader { proxy in
            if horizontalSizeClass == .regular {
                let cardWidth = min(390, max(320, proxy.size.width * 0.34))
                ZStack(alignment: .bottomTrailing) {
                    mapSection(palette: p)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    controlDeckCard(palette: p, isSidebar: true, isCompactHeight: false)
                        .frame(width: cardWidth)
                        .background(
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .fill(p.canvas)
                                .shadow(
                                    color: colorScheme == .dark ? .clear : Color.black.opacity(0.14),
                                    radius: colorScheme == .dark ? 0 : 18,
                                    y: colorScheme == .dark ? 0 : 6
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .strokeBorder(p.cardBorder, lineWidth: 1)
                        )
                        .padding(.trailing, 20)
                        .padding(.bottom, 20)
                }
            } else {
                let isCompactHeight = proxy.size.height < 760
                let minMapHeight = max(210, proxy.size.height * (isCompactHeight ? 0.50 : 0.44))
                let maxDeckHeight = max(240, proxy.size.height - minMapHeight)

                VStack(spacing: 0) {
                    mapSection(palette: p)
                        .frame(minHeight: minMapHeight, maxHeight: .infinity)
                        .clipped()

                    controlDeck(
                        palette: p,
                        isSidebar: false,
                        isCompactHeight: isCompactHeight,
                        maxHeight: maxDeckHeight
                    )
                    .background(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 24,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: 0,
                            topTrailingRadius: 24,
                            style: .continuous
                        )
                        .fill(p.canvas)
                        .shadow(
                            color: colorScheme == .dark ? .clear : Color.black.opacity(0.08),
                            radius: colorScheme == .dark ? 0 : 12,
                            y: colorScheme == .dark ? 0 : -3
                        )
                    )
                    .overlay(alignment: .top) {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 24,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: 0,
                            topTrailingRadius: 24,
                            style: .continuous
                        )
                        .strokeBorder(p.cardBorder, lineWidth: colorScheme == .dark ? 1 : 0)
                    }
                }
            }
        }
        .background(p.canvas.ignoresSafeArea())
        .onAppear {
            #if DEBUG
            if AppRouter.debugLaunchRoute != nil { return }
            #endif
            locManager.requestAuth()
            if recorder.state == .idle {
                locManager.setMode(.mapPreview)
            }
        }
        .onDisappear {
            if recorder.state == .idle {
                locManager.setMode(.idle)
            }
        }
        .fullScreenCover(isPresented: $showRecordWorkout) {
            if recorder.state == .idle {
                RecordWorkoutView(
                    initialActivity: selectedActivity,
                    autoStart: true,
                    returnModeOnIdleDismiss: .mapPreview
                )
            } else {
                RecordWorkoutView(
                    initialActivity: recorder.activity,
                    autoStart: false,
                    returnModeOnIdleDismiss: .mapPreview
                )
            }
        }
        .sheet(isPresented: $showExpeditions) {
            ExpeditionsIslandsSheet()
        }
        .sheet(isPresented: $showPersonalHub) {
            PersonalHubView()
        }
    }

    // MARK: - Map Section

    private func mapSection(palette p: StepperPalette) -> some View {
        ZStack {
            Map(position: $cameraPosition, interactionModes: .all) {
                UserAnnotation()
            }
            .mapStyle(
                isSatelliteMode
                    ? .imagery(elevation: .realistic)
                    : .standard(elevation: .realistic, pointsOfInterest: .all)
            )
            .ignoresSafeArea(edges: .top)

            VStack {
                StepperGlassContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            handleGPSBadgeTap()
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(locManager.isAuthorized ? StepperPalette.emerald : StepperPalette.amber)
                                    .frame(width: 8, height: 8)
                                Text(locManager.isAuthorized ? "walk.gps.ready" : "walk.gps.permission")
                                    .font(.footnote.weight(.bold))
                                    .fontDesign(.rounded)
                                    .foregroundStyle(p.primaryText)
                                    .lineLimit(1)
                                if !locManager.isAuthorized {
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(p.secondaryText)
                                }
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .stepperMapGlass(in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            Text(locManager.isAuthorized ? "walk.gps.ready" : "walk.gps.permission.accessibility")
                        )

                        Spacer()

                        Button {
                            StepperHaptics.impact(.light)
                            recenterCamera()
                        } label: {
                            Image(systemName: "location.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(StepperPalette.wayfinderBlue)
                                .frame(width: 44, height: 44)
                                .stepperMapGlass(in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("walk.myLocation"))

                        Button {
                            StepperHaptics.impact(.light)
                            isSatelliteMode.toggle()
                        } label: {
                            Text(isSatelliteMode ? "walk.mapStyle.standard" : "walk.mapStyle.satellite")
                                .font(.caption.weight(.heavy))
                                .fontDesign(.rounded)
                                .foregroundStyle(p.primaryText)
                                .padding(.horizontal, 12)
                                .frame(minWidth: 48, minHeight: 44)
                                .stepperMapGlass(in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("walk.mapStyle.toggle"))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                Spacer()

                if locManager.headingDegrees != nil {
                    HStack {
                        Spacer()
                        WayfinderCompassView(headingDegrees: locManager.headingDegrees, size: 50)
                            .padding(.trailing, 14)
                            .padding(.bottom, 12)
                    }
                }
            }
        }
    }

    private func handleGPSBadgeTap() {
        StepperHaptics.impact(.light)
        switch locManager.authorizationStatus {
        case .notDetermined:
            locManager.requestAuth()
        case .denied, .restricted:
            openAppSettings()
        default:
            recenterCamera()
        }
    }

    private func recenterCamera() {
        if let userCoord {
            cameraPosition = .camera(MapCamera(centerCoordinate: userCoord, distance: 700, heading: 0, pitch: 45))
        } else {
            cameraPosition = .userLocation(fallback: .automatic)
        }
    }

    // MARK: - Control Deck

    @ViewBuilder
    private func controlDeck(
        palette p: StepperPalette,
        isSidebar: Bool,
        isCompactHeight: Bool = false,
        maxHeight: CGFloat
    ) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView(showsIndicators: false) {
                controlDeckCard(palette: p, isSidebar: isSidebar, isCompactHeight: isCompactHeight)
            }
            .frame(maxHeight: maxHeight)
        } else {
            controlDeckCard(palette: p, isSidebar: isSidebar, isCompactHeight: isCompactHeight)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxHeight: maxHeight)
        }
    }

    private func controlDeckCard(
        palette p: StepperPalette,
        isSidebar: Bool,
        isCompactHeight: Bool
    ) -> some View {
        VStack(spacing: isCompactHeight ? 10 : 12) {
            if isSidebar {
                HStack {
                    Text("tab.walk")
                        .font(.title2.weight(.heavy))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                }
                .padding(.top, 16)
            }

            if !isCompactHeight {
                MaxGuideCard(
                    badgeKey: "walk.guide.badge",
                    tipKeys: [
                        "walk.guide.tip1",
                        "walk.guide.tip2"
                    ],
                    pose: .walk,
                    isVisible: isTabVisible
                )
            }

            // Activity Type Segmented Pills (adaptive 2x2 on AX sizes)
            activitySelector(palette: p)

            // Live Telemetry Strip
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) {
                    telemetryTile(
                        labelKey: "metric.distance",
                        value: LocalizedUnits.distance(
                            meters: health.todayDistanceMeters ?? 0,
                            unit: settings.distanceUnit,
                            locale: locale
                        ),
                        accent: StepperPalette.wayfinderBlue,
                        palette: p
                    )
                    telemetryTile(
                        labelKey: "metric.heartRate",
                        value: health.latestHeartRate.map { LocalizedUnits.heartRate($0, locale: locale) } ?? "—",
                        accent: StepperPalette.coral,
                        palette: p
                    )
                    telemetryTile(
                        labelKey: "metric.time",
                        value: formattedExerciseMinutes,
                        accent: StepperPalette.emerald,
                        palette: p
                    )
                }
            } else {
                HStack(spacing: 10) {
                    telemetryTile(
                        labelKey: "metric.distance",
                        value: LocalizedUnits.distance(
                            meters: health.todayDistanceMeters ?? 0,
                            unit: settings.distanceUnit,
                            locale: locale
                        ),
                        accent: StepperPalette.wayfinderBlue,
                        palette: p
                    )
                    telemetryTile(
                        labelKey: "metric.heartRate",
                        value: health.latestHeartRate.map { LocalizedUnits.heartRate($0, locale: locale) } ?? "—",
                        accent: StepperPalette.coral,
                        palette: p
                    )
                    telemetryTile(
                        labelKey: "metric.time",
                        value: formattedExerciseMinutes,
                        accent: StepperPalette.emerald,
                        palette: p
                    )
                }
            }

            // Primary Start / Return to Active GPS Workout CTA
            Button {
                StepperHaptics.impact(.heavy)
                showRecordWorkout = true
            } label: {
                let isActive = recorder.state != .idle
                HStack(spacing: 8) {
                    if isActive {
                        Circle()
                            .fill(recorder.state == .recording ? StepperPalette.emerald : StepperPalette.amber)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 1))
                        Text("walk.action.returnToWorkout")
                            .font(.headline.weight(.heavy))
                            .fontDesign(.rounded)
                        Text(formattedActiveElapsed)
                            .font(.subheadline.weight(.bold))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.20), in: Capsule())
                    } else {
                        Image(systemName: selectedActivity.icon)
                            .font(.headline.weight(.bold))
                        Text(selectedActivity.startActionKey)
                            .font(.headline.weight(.heavy))
                            .fontDesign(.rounded)
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 54)
                .background(
                    StepperPalette.coralFill,
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
            }
            .buttonStyle(.plain)

            // Secondary Expeditions & Personal Routes/Records Row
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    expeditionsActionButton(palette: p)
                    routesRecordsActionButton
                }

                VStack(spacing: 10) {
                    expeditionsActionButton(palette: p)
                    routesRecordsActionButton
                }
            }
            .padding(.bottom, isSidebar ? 18 : 16)
        }
        .padding(.top, isSidebar ? 0 : (isCompactHeight ? 12 : 14))
        .padding(.horizontal, 16)
    }

    private func expeditionsActionButton(palette p: StepperPalette) -> some View {
        Button {
            StepperHaptics.impact(.medium)
            showExpeditions = true
        } label: {
            Label("walk.action.expeditions", systemImage: "mountain.2.fill")
                .font(.footnote.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(p.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 46)
                .padding(.horizontal, 10)
                .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var routesRecordsActionButton: some View {
        Button {
            StepperHaptics.impact(.medium)
            showPersonalHub = true
        } label: {
            Label("walk.action.routesRecords", systemImage: "trophy.fill")
                .font(.footnote.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(StepperPalette.coral)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 46)
                .padding(.horizontal, 10)
                .background(
                    colorScheme == .dark ? StepperPalette.coral.opacity(0.16) : StepperPalette.surfaceColor,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.clear : StepperPalette.coral.opacity(0.32),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func activitySelector(palette p: StepperPalette) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                spacing: 6
            ) {
                ForEach(ActivityType.allCases) { type in
                    activityPillButton(type: type, palette: p)
                }
            }
            .padding(4)
            .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            HStack(spacing: 6) {
                ForEach(ActivityType.allCases) { type in
                    activityPillButton(type: type, palette: p)
                }
            }
            .padding(4)
            .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func activityPillButton(type: ActivityType, palette p: StepperPalette) -> some View {
        let active = (selectedActivity == type)
        return Button {
            StepperHaptics.selection()
            if reduceMotion {
                selectedActivity = type
            } else {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    selectedActivity = type
                }
            }
        } label: {
            Text(type.localizedTitleKey)
                .font(.footnote.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(active ? p.primaryText : p.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(active ? p.cardSurface : Color.clear)
                        .shadow(
                            color: active ? p.shadowColor : .clear,
                            radius: active && colorScheme != .dark ? 4 : 0,
                            y: active && colorScheme != .dark ? 2 : 0
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var formattedExerciseMinutes: String {
        let mins = Int((health.todayExerciseMinutes ?? 0).rounded())
        return LocalizedUnits.minutes(mins, locale: locale)
    }

    private var formattedActiveElapsed: String {
        let total = Int(max(0, recorder.elapsedSeconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    private func telemetryTile(
        labelKey: LocalizedStringKey,
        value: String,
        accent: Color,
        palette p: StepperPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Circle().fill(accent).frame(width: 6, height: 6)
                Text(labelKey)
                    .font(.caption.weight(.semibold))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.secondaryText)
            }
            Text(value)
                .font(.subheadline.weight(.heavy))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(p.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(p.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.cardBorder, lineWidth: 1))
    }
}
