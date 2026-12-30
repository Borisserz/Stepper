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
    @Environment(\.locale) private var locale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(HealthKitManager.self) private var health
    @Environment(SettingsStore.self) private var settings

    @AppStorage("stepper.activeIslandID") private var activeIslandID: String = "kyoto"
    @State private var tiltX: Double = 0
    @State private var tiltY: Double = 0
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
                        ZStack(alignment: .topLeading) {
                            Image(island.imageName)
                                .resizable()
                                .scaledToFill()
                                .aspectRatio(4.0 / 3.0, contentMode: .fit)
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

                            HStack {
                                Label(island.badgeKey, systemImage: "map.fill")
                                    .font(.caption.weight(.bold))
                                    .fontDesign(.rounded)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.black.opacity(0.55), in: Capsule())

                                Spacer()

                                Text("\(Int((progress * 100).rounded()))%")
                                    .font(.caption.weight(.heavy))
                                    .fontDesign(.rounded)
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(island.fillColor, in: Capsule())
                            }
                            .padding(14)
                        }
                        .offset(y: (!reduceMotion && floatPhase) ? -4 : 3)
                        .rotation3DEffect(.degrees(reduceMotion ? 0 : tiltX), axis: (x: 0, y: 1, z: 0), perspective: 0.65)
                        .rotation3DEffect(.degrees(reduceMotion ? 0 : tiltY), axis: (x: 1, y: 0, z: 0), perspective: 0.65)
                        .gesture(
                            DragGesture(minimumDistance: 4)
                                .onChanged { val in
                                    guard !reduceMotion else { return }
                                    tiltX = max(-12, min(12, Double(val.translation.width) * 0.08))
                                    tiltY = max(-8, min(8, -Double(val.translation.height) * 0.06))
                                }
                                .onEnded { _ in
                                    guard !reduceMotion else { return }
                                    withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                                        tiltX = 0
                                        tiltY = 0
                                    }
                                }
                        )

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
                                    Text("expedition.walked \(settings.distanceUnit.format(meters: walkedMeters)) \(settings.distanceUnit.symbol(locale: locale))")
                                        .font(.footnote.weight(.bold))
                                        .fontDesign(.rounded)
                                        .monospacedDigit()
                                        .foregroundStyle(island.accentColor)
                                    Spacer()
                                    Text("expedition.goal \(settings.distanceUnit.format(meters: totalMeters)) \(settings.distanceUnit.symbol(locale: locale))")
                                        .font(.footnote.weight(.semibold))
                                        .fontDesign(.rounded)
                                        .monospacedDigit()
                                        .foregroundStyle(p.secondaryText)
                                }

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(p.subtleSurface)
                                        if progress > 0 {
                                            Capsule()
                                                .fill(island.accentColor)
                                                .frame(width: max(8, geo.size.width * progress))
                                        }
                                    }
                                }
                                .frame(height: 10)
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
                                                .frame(height: 84)
                                                .clipShape(.rect(cornerRadius: 16))
                                                .accessibilityHidden(true)

                                            Text(item.titleKey)
                                                .font(.footnote.weight(.bold))
                                                .fontDesign(.rounded)
                                                .foregroundStyle(p.primaryText)
                                                .lineLimit(1)

                                            Text(LocalizedUnits.distance(meters: item.totalKm * 1000, unit: settings.distanceUnit, locale: locale))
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
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                    floatPhase = true
                }
            }
        }
    }
}
