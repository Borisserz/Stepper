//
//  ExpeditionsIslandsSheet.swift
//  Stepper
//
//  Yoga-Sanctuary inspired 4:3 Sculpted Floating 3D Island Expeditions:
//  - 4 high-resolution sculpted diorama islands (Kyoto, Camino, Iceland Skogafoss, Tour du Mont Blanc)
//  - Interactive 3D finger tilt, alive floating levitation, glowing milestone beacon & 4-island thumbnail switcher
//  - Progress wired directly to real HealthKit cumulative distance!
//

import SwiftUI

struct ExpeditionIsland: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let imageName: String
    let totalKm: Double
    let accentColor: Color
    let badge: String

    static let all: [ExpeditionIsland] = [
        ExpeditionIsland(
            id: "kyoto",
            title: "Киото → Токио",
            subtitle: "Токайдо · храмы сакуры и Фудзи",
            imageName: "IslandKyoto",
            totalKm: 492,
            accentColor: StepperPalette.coral,
            badge: "Япония"
        ),
        ExpeditionIsland(
            id: "camino",
            title: "Камино-де-Сантьяго",
            subtitle: "Испания · золотые холмы и соборы",
            imageName: "IslandCamino",
            totalKm: 780,
            accentColor: StepperPalette.amber,
            badge: "Испания"
        ),
        ExpeditionIsland(
            id: "iceland",
            title: "Скогафосс · Исландия",
            subtitle: "Водопады, мох и северный ветер",
            imageName: "IslandIceland",
            totalKm: 320,
            accentColor: StepperPalette.emerald,
            badge: "Исландия"
        ),
        ExpeditionIsland(
            id: "alps",
            title: "Тур дю Монблан",
            subtitle: "Альпы · ледники и горные хижины",
            imageName: "IslandAlps",
            totalKm: 170,
            accentColor: StepperPalette.wayfinderBlue,
            badge: "Альпы"
        )
    ]
}

struct ExpeditionsIslandsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(HealthKitManager.self) private var health

    @AppStorage("stepper.activeIslandID") private var activeIslandID: String = "kyoto"
    @State private var tiltX: Double = 0
    @State private var tiltY: Double = 0
    @State private var floatPhase: Bool = false

    private var activeIsland: ExpeditionIsland {
        ExpeditionIsland.all.first(where: { $0.id == activeIslandID }) ?? ExpeditionIsland.all[0]
    }

    private var walkedKm: Double {
        if health.lifetimeDistanceMeters > 0 {
            return health.lifetimeDistanceMeters / 1000.0
        }
        let recentSteps = health.recentDailySteps.values.reduce(0, +)
        let today = health.todaySteps ?? 0
        let totalSteps = max(recentSteps, today)
        return (totalSteps * 0.74) / 1000.0
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        let island = activeIsland
        let progress = min(1.0, walkedKm / max(1, island.totalKm))

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        // Hero 4:3 Sculpted Floating Island Showcase with Interactive 3D Tilt!
                        ZStack {
                            // Atmospheric ambient aura behind floating island
                            RadialGradient(
                                colors: [island.accentColor.opacity(colorScheme == .dark ? 0.30 : 0.16), Color.clear],
                                center: .center,
                                startRadius: 16,
                                endRadius: 185
                            )
                            .blur(radius: 18)

                            VStack(spacing: 0) {
                                ZStack(alignment: .topLeading) {
                                    Image(island.imageName)
                                        .resizable()
                                        .scaledToFill()
                                        .aspectRatio(4.0 / 3.0, contentMode: .fit)
                                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                                .strokeBorder(
                                                    LinearGradient(
                                                        colors: [Color.white.opacity(0.45), island.accentColor.opacity(0.25)],
                                                        startPoint: .topLeading,
                                                        endPoint: .bottomTrailing
                                                    ),
                                                    lineWidth: 1.5
                                                )
                                        )
                                        .shadow(
                                            color: island.accentColor.opacity(colorScheme == .dark ? 0.32 : 0.18),
                                            radius: 22,
                                            y: floatPhase ? 18 : 12
                                        )

                                    HStack {
                                        Label(island.badge, systemImage: "sparkles")
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 6)
                                            .background(.ultraThinMaterial, in: Capsule())
                                        Spacer()
                                        Text("\(Int((progress * 100).rounded()))%")
                                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(island.accentColor, in: Capsule())
                                    }
                                    .padding(14)
                                }
                                .offset(y: floatPhase ? -5 : 4)
                                .rotation3DEffect(.degrees(tiltX), axis: (x: 0, y: 1, z: 0), perspective: 0.65)
                                .rotation3DEffect(.degrees(tiltY), axis: (x: 1, y: 0, z: 0), perspective: 0.65)
                                .gesture(
                                    DragGesture(minimumDistance: 2)
                                        .onChanged { val in
                                            tiltX = max(-14, min(14, Double(val.translation.width) * 0.08))
                                            tiltY = max(-10, min(10, -Double(val.translation.height) * 0.06))
                                        }
                                        .onEnded { _ in
                                            withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) {
                                                tiltX = 0
                                                tiltY = 0
                                            }
                                        }
                                )
                            }
                        }

                        // Expedition details + live HealthKit progress bar
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(island.title)
                                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                                        .foregroundStyle(p.primaryText)
                                    Text(island.subtitle)
                                        .font(.system(size: 13, weight: .medium, design: .rounded))
                                        .foregroundStyle(p.secondaryText)
                                }
                                Spacer()
                            }

                            VStack(spacing: 6) {
                                HStack {
                                    Text(String(format: "%.1f км пройдено", walkedKm))
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(island.accentColor)
                                    Spacer()
                                    Text("Цель · \(Int(island.totalKm)) км")
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(p.secondaryText)
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(p.subtleSurface)
                                        Capsule()
                                            .fill(
                                                LinearGradient(
                                                    colors: [island.accentColor, island.accentColor.opacity(0.7)],
                                                    startPoint: .leading,
                                                    endPoint: .trailing
                                                )
                                            )
                                            .frame(width: max(12, geo.size.width * progress))
                                    }
                                }
                                .frame(height: 10)
                            }
                        }
                        .stepperCard(cornerRadius: 24, padding: 16)

                        // 4-Island Thumbnail Switcher Strip
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Выбери 3D-остров экспедиции")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(p.primaryText)

                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                                ForEach(ExpeditionIsland.all) { item in
                                    let selected = (item.id == island.id)
                                    Button {
                                        triggerImpact(style: .medium)
                                        withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                                            activeIslandID = item.id
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Image(item.imageName)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(height: 82)
                                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                            Text(item.title)
                                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                                .foregroundStyle(p.primaryText)
                                                .lineLimit(1)
                                            Text("\(Int(item.totalKm)) км")
                                                .font(.system(size: 11, weight: .semibold, design: .rounded))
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
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("3D-экспедиции")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(StepperPalette.coral)
                }
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                    floatPhase = true
                }
            }
        }
    }
}
