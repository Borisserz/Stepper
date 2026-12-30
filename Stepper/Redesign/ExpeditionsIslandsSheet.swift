//
//  ExpeditionsIslandsSheet.swift
//  Stepper
//
//  Illustrated 2.5D Expedition Cards wired directly to real Apple Health
//  cumulative walking & running distance (`health.lifetimeDistanceMeters`).
//  Respects Reduce Motion, Dynamic Type, user distance units, and iPad layouts.
//

import SwiftUI

struct ExpeditionIsland: Identifiable, Equatable {
    let id: String
    let titleKey: LocalizedStringKey
    let subtitleKey: LocalizedStringKey
    let imageName: String
    let totalKm: Double
    let accentColor: Color
    let fillColor: Color
    let badgeKey: LocalizedStringKey

    static func == (lhs: ExpeditionIsland, rhs: ExpeditionIsland) -> Bool {
        lhs.id == rhs.id
    }

    static func formatDistanceValue(meters: Double, unit: DistanceUnit, locale: Locale) -> String {
        let value = unit == .kilometres ? (meters / 1000.0) : (meters / 1609.344)
        let isWhole = abs(value - value.rounded()) < 0.005
        return value.formatted(
            .number
                .precision(.fractionLength(isWhole ? 0 : 2))
                .locale(locale)
        )
    }

    static func formatDistance(meters: Double, unit: DistanceUnit, locale: Locale) -> String {
        "\(formatDistanceValue(meters: meters, unit: unit, locale: locale)) \(unit.symbol(locale: locale))"
    }

    static let all: [ExpeditionIsland] = [
        ExpeditionIsland(
            id: "kyoto",
            titleKey: "expedition.kyoto.title",
            subtitleKey: "expedition.kyoto.subtitle",
            imageName: "IslandKyoto",
            totalKm: 492,
            accentColor: StepperPalette.coral,
            fillColor: StepperPalette.coralFill,
            badgeKey: "expedition.kyoto.badge"
        ),
        ExpeditionIsland(
            id: "camino",
            titleKey: "expedition.camino.title",
            subtitleKey: "expedition.camino.subtitle",
            imageName: "IslandCamino",
            totalKm: 780,
            accentColor: StepperPalette.amber,
            fillColor: StepperPalette.coralFill,
            badgeKey: "expedition.camino.badge"
        ),
        ExpeditionIsland(
            id: "iceland",
            titleKey: "expedition.iceland.title",
            subtitleKey: "expedition.iceland.subtitle",
            imageName: "IslandIceland",
            totalKm: 320,
            accentColor: StepperPalette.emerald,
            fillColor: StepperPalette.emeraldFill,
            badgeKey: "expedition.iceland.badge"
        ),
        ExpeditionIsland(
            id: "alps",
            titleKey: "expedition.alps.title",
            subtitleKey: "expedition.alps.subtitle",
            imageName: "IslandAlps",
            totalKm: 170,
            accentColor: StepperPalette.wayfinderBlue,
            fillColor: StepperPalette.wayfinderBlueFill,
            badgeKey: "expedition.alps.badge"
        )
    ]
}

struct ExpeditionsIslandsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(HealthKitManager.self) private var health
    @Environment(SettingsStore.self) private var settings

    @AppStorage("stepper.activeIslandID") private var activeIslandID: String = "kyoto"
    @State private var tiltPulse: Double = 0
    @State private var floatPhase: Bool = false

    private var activeIsland: ExpeditionIsland {
        ExpeditionIsland.all.first(where: { $0.id == activeIslandID }) ?? ExpeditionIsland.all[0]
    }

    private var walkedMeters: Double {
        if health.lifetimeDistanceMeters > 0 {
            return health.lifetimeDistanceMeters
        }
        return health.todayDistanceMeters ?? 0
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        let island = activeIsland
        let totalMeters = max(1.0, island.totalKm * 1000.0)
        let progress = min(1.0, walkedMeters / totalMeters)
        let columns = horizontalSizeClass == .regular
            ? Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)
            : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        // Hero 4:3 Illustrated 2.5D Expedition Card
                        let progressPercent = Int((progress * 100).rounded())
                        ZStack(alignment: .top) {
                            Image(island.imageName)
                                .resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity)
                                .aspectRatio(4.0 / 3.0, contentMode: .fit)
                                .clipped()
                                .clipShape(.rect(cornerRadius: 26))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                                        .strokeBorder(p.cardBorder, lineWidth: 1)
                                )
                                .shadow(
                                    color: colorScheme == .dark ? .clear : island.accentColor.opacity(0.16),
                                    radius: colorScheme == .dark ? 0 : 18,
                                    y: colorScheme == .dark ? 0 : (floatPhase && !reduceMotion ? 14 : 10)
                                )
                                .offset(y: (!reduceMotion && floatPhase) ? -4 : 3)
                                .rotation3DEffect(
                                    .degrees(reduceMotion ? 0 : tiltPulse),
                                    axis: (x: 0.25, y: 1, z: 0),
                                    perspective: 0.65
                                )
                                .onTapGesture {
                                    guard !reduceMotion else { return }
                                    StepperHaptics.impact(.light)
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.65)) {
                                        tiltPulse = tiltPulse >= 0 ? -5 : 5
                                    }
                                    Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(260))
                                        withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                                            tiltPulse = 0
                                        }
                                    }
                                }

                            HStack(spacing: 8) {
                                Label(island.badgeKey, systemImage: "map.fill")
                                    .font(.caption.weight(.bold))
                                    .fontDesign(.rounded)
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background {
                                        Capsule().fill(Color.black.opacity(0.55))
                                    }
                                    .compositingGroup()

                                Spacer(minLength: 8)

                                Text(verbatim: "\(progressPercent)%")
                                    .font(.caption.weight(.heavy))
                                    .fontDesign(.rounded)
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background {
                                        Capsule().fill(island.fillColor)
                                    }
                                    .compositingGroup()
                            }
                            .padding(14)
                            .allowsHitTesting(false)
                            .transaction { $0.animation = nil }
                        }

                        // Expedition details + real Apple Health distance progress
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(island.titleKey)
                                    .font(.title2.weight(.heavy))
                                    .fontDesign(.rounded)
                                    .foregroundStyle(p.primaryText)
                                Text(island.subtitleKey)
                                    .font(.subheadline)
                                    .foregroundStyle(p.secondaryText)
                            }

                            VStack(spacing: 8) {
                                HStack {
                                    Text("expedition.walked \(ExpeditionIsland.formatDistanceValue(meters: walkedMeters, unit: settings.distanceUnit, locale: locale)) \(settings.distanceUnit.symbol(locale: locale))")
                                        .font(.footnote.weight(.bold))
                                        .fontDesign(.rounded)
                                        .monospacedDigit()
                                        .foregroundStyle(island.accentColor)
                                    Spacer()
                                    Text("expedition.goal \(ExpeditionIsland.formatDistanceValue(meters: totalMeters, unit: settings.distanceUnit, locale: locale)) \(settings.distanceUnit.symbol(locale: locale))")
                                        .font(.footnote.weight(.semibold))
                                        .fontDesign(.rounded)
                                        .monospacedDigit()
                                        .foregroundStyle(p.secondaryText)
                                }

                                ProgressView(value: progress)
                                    .progressViewStyle(.linear)
                                    .tint(island.accentColor)
                                    .scaleEffect(x: 1.0, y: 1.75, anchor: .center)
                                    .padding(.vertical, 3)
                                    .accessibilityLabel(Text(island.titleKey))
                                    .accessibilityValue("\(Int((progress * 100).rounded()))%")
                            }

                            Text("expedition.healthNote")
                                .font(.caption)
                                .foregroundStyle(p.secondaryText)
                        }
                        .stepperCard(cornerRadius: 24, padding: 16)

                        // 4-Route Switcher Grid
                        VStack(alignment: .leading, spacing: 10) {
                            Text("expedition.picker.title")
                                .font(.subheadline.weight(.bold))
                                .fontDesign(.rounded)
                                .foregroundStyle(p.primaryText)

                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(ExpeditionIsland.all) { item in
                                    let selected = (item.id == island.id)
                                    Button {
                                        StepperHaptics.selection()
                                        if reduceMotion {
                                            activeIslandID = item.id
                                        } else {
                                            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) {
                                                activeIslandID = item.id
                                            }
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Image(item.imageName)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(maxWidth: .infinity)
                                                .frame(height: 84)
                                                .clipped()
                                                .clipShape(.rect(cornerRadius: 16))
                                                .accessibilityHidden(true)

                                            Text(item.titleKey)
                                                .font(.footnote.weight(.bold))
                                                .fontDesign(.rounded)
                                                .foregroundStyle(p.primaryText)
                                                .lineLimit(1)

                                            Text(ExpeditionIsland.formatDistance(meters: item.totalKm * 1000, unit: settings.distanceUnit, locale: locale))
                                                .font(.caption.weight(.semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(selected ? item.accentColor : p.secondaryText)
                                        }
                                        .padding(8)
                                        .background(p.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                                .strokeBorder(selected ? item.accentColor : p.cardBorder, lineWidth: selected ? 2 : 1)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 780)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                }
            }
            .navigationTitle(Text("expedition.navTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(StepperPalette.coral)
                }
            }
            .onAppear {
                updateFloatAnimation()
            }
            .onChange(of: scenePhase) { _, _ in
                updateFloatAnimation()
            }
            .onChange(of: reduceMotion) { _, _ in
                updateFloatAnimation()
            }
        }
        .presentationSizing(.page)
    }

    private func updateFloatAnimation() {
        if scenePhase == .active && !reduceMotion {
            withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                floatPhase = true
            }
        } else {
            withAnimation(.default) {
                floatPhase = false
                tiltPulse = 0
            }
        }
    }
}
