//
//  WalkGPSTabView.swift
//  Stepper
//
//  Tab 2 — «Прогулка (GPS)»:
//  - Interactive Apple Maps with realistic elevation, Day/Satellite toggle & Wayfinder Titanium Compass
//  - Animated 3D Running Pixar Max (stepper_max_walk_run.usdz) pacing on map & in rival card
//  - Live HealthKit HR + CoreLocation speed/distance + real RecordWorkoutView integration
//  - Direct access to 3D Sculpted Island Expeditions & Clubs/Duels Hub
//

import MapKit
import SwiftUI

struct WalkGPSTabView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(HealthKitManager.self) private var health
    @Environment(SettingsStore.self) private var settings
    @Environment(LocationManager.self) private var locManager
    @Environment(WorkoutRecorder.self) private var recorder

    @State private var cameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var isSatelliteMode: Bool = false
    @State private var selectedActivity: ActivityType = .walk
    @State private var showRecordWorkout: Bool = false
    @State private var showExpeditions: Bool = false
    @State private var showHub: Bool = false

    private var userCoord: CLLocationCoordinate2D? {
        locManager.location?.coordinate
    }

    private var rivalCoord: CLLocationCoordinate2D? {
        guard let userCoord else { return nil }
        return CLLocationCoordinate2D(latitude: userCoord.latitude + 0.0012, longitude: userCoord.longitude + 0.0014)
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        ZStack(alignment: .bottom) {
            // Top Half: Native Interactive Apple Maps with Live 3D Running Pixar Max + Wayfinder Compass!
            VStack(spacing: 0) {
                ZStack {
                    Map(position: $cameraPosition, interactionModes: .all) {
                        UserAnnotation()
                        if let rivalCoord {
                            Annotation("Макс", coordinate: rivalCoord) {
                                VStack(spacing: 2) {
                                    MaxMascot3DView(pose: .walk, interactive: false, isMapRunner: true)
                                        .frame(width: 58, height: 68)
                                    Text("Макс")
                                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(StepperPalette.coral, in: Capsule())
                                        .shadow(color: StepperPalette.coral.opacity(0.45), radius: 5)
                                }
                            }
                        }
                    }
                    .mapStyle(isSatelliteMode ? .imagery(elevation: .realistic) : .standard(elevation: .realistic, pointsOfInterest: .all))
                    .ignoresSafeArea(edges: .top)

                    // Top Floating Map Pills + Wayfinder Compass
                    VStack {
                        HStack(spacing: 8) {
                            Label("Соперник · Макс", systemImage: "figure.run")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(StepperPalette.coral, in: Capsule())
                                .shadow(color: StepperPalette.coral.opacity(0.35), radius: 8, y: 3)

                            Spacer()

                            Button {
                                triggerImpact(style: .light)
                                withAnimation {
                                    if let userCoord {
                                        cameraPosition = .camera(MapCamera(centerCoordinate: userCoord, distance: 700, heading: 0, pitch: 45))
                                    } else {
                                        cameraPosition = .userLocation(fallback: .automatic)
                                    }
                                }
                            } label: {
                                Image(systemName: "location.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(StepperPalette.wayfinderBlue)
                                    .frame(width: 36, height: 36)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                            .accessibilityLabel("Моё местоположение")

                            Button {
                                triggerImpact(style: .light)
                                isSatelliteMode.toggle()
                            } label: {
                                Text(isSatelliteMode ? "MAP" : "SAT")
                                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                                    .foregroundStyle(p.primaryText)
                                    .padding(.horizontal, 10)
                                    .frame(height: 36)
                                    .background(.ultraThinMaterial, in: Capsule())
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)

                        Spacer()

                        HStack {
                            Spacer()
                            WayfinderCompassView(headingDegrees: locManager.headingDegrees ?? 0, size: 50)
                                .padding(.trailing, 14)
                                .padding(.bottom, 12)
                        }
                    }
                }
                .frame(maxHeight: .infinity)

                // Bottom Control Sheet Deck
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        Capsule()
                            .fill(p.secondaryText.opacity(0.32))
                            .frame(width: 38, height: 4)
                            .padding(.top, 8)

                        // Pixar Max Rival Card (Animated Walk_Run 3D USDZ)
                        MaxGuideCard(
                            badge: "МАКС · СОПЕРНИК",
                            tips: [
                                "Запусти GPS-прогулку — я построю маршрут вокруг тебя и буду держать заданный темп!",
                                "После финиша тренировка автоматически сохранится в Apple Health и историю."
                            ],
                            pose: .walk
                        )

                        // Activity Type Segmented Pills
                        HStack(spacing: 8) {
                            ForEach(ActivityType.allCases, id: \.self) { type in
                                let active = (selectedActivity == type)
                                Button {
                                    triggerImpact(style: .light)
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                        selectedActivity = type
                                    }
                                } label: {
                                    Text(activityRussianTitle(type))
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .foregroundStyle(active ? p.primaryText : p.secondaryText)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(active ? p.cardSurface : Color.clear)
                                                .shadow(color: active ? p.shadowColor : .clear, radius: 5, y: 2)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                        .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))

                        // Live Telemetry Strip (Real HealthKit HR + Distance + Pace)
                        HStack(spacing: 10) {
                            telemetryTile(
                                label: "Дистанция",
                                value: "\(settings.distanceUnit.format(meters: health.todayDistanceMeters ?? 0)) \(settings.distanceUnit == .kilometres ? "км" : "ми")",
                                accent: StepperPalette.wayfinderBlue,
                                palette: p
                            )
                            telemetryTile(
                                label: "Пульс",
                                value: health.latestHeartRate.map { "\(Int($0.rounded())) BPM" } ?? "— BPM",
                                accent: StepperPalette.coral,
                                palette: p
                            )
                            telemetryTile(
                                label: "Активность",
                                value: "\(Int((health.todayExerciseMinutes ?? 0).rounded())) мин",
                                accent: StepperPalette.emerald,
                                palette: p
                            )
                        }

                        // Primary Start GPS Workout CTA (launches real RecordWorkoutView!)
                        Button {
                            triggerImpact(style: .heavy)
                            showRecordWorkout = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: selectedActivity.icon)
                                    .font(.system(size: 16, weight: .bold))
                                Text("Начать · \(activityRussianTitle(selectedActivity))")
                                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                LinearGradient(
                                    colors: [StepperPalette.coral, StepperPalette.coralGlow],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                            )
                            .shadow(color: StepperPalette.coral.opacity(0.35), radius: 12, y: 5)
                        }

                        // Secondary Hub & 3D Islands Row
                        HStack(spacing: 10) {
                            Button {
                                triggerImpact(style: .medium)
                                showExpeditions = true
                            } label: {
                                Label("3D-острова", systemImage: "mountain.2.fill")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(p.primaryText)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }

                            Button {
                                triggerImpact(style: .medium)
                                showHub = true
                            } label: {
                                Label("Клубы и дуэли", systemImage: "trophy.fill")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(StepperPalette.coral)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(StepperPalette.coral.opacity(colorScheme == .dark ? 0.16 : 0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                        .padding(.bottom, 16)
                    }
                    .padding(.horizontal, 16)
                }
                .frame(height: 390)
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 28,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 28,
                        style: .continuous
                    )
                    .fill(p.canvas)
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.10), radius: 18, y: -4)
                )
            }
        }
        .onAppear {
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
            RecordWorkoutView(initialActivity: selectedActivity)
        }
        .sheet(isPresented: $showExpeditions) {
            ExpeditionsIslandsSheet()
        }
        .fullScreenCover(isPresented: $showHub) {
            RoutesAndChallengesHub()
        }
    }

    private func activityRussianTitle(_ type: ActivityType) -> String {
        switch type {
        case .walk: return "Ходьба"
        case .run: return "Бег"
        case .hike: return "Хайк"
        case .ride: return "Вело"
        }
    }

    private func telemetryTile(label: String, value: String, accent: Color, palette p: StepperPalette) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Circle().fill(accent).frame(width: 6, height: 6)
                Text(label)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(p.secondaryText)
            }
            Text(value)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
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
