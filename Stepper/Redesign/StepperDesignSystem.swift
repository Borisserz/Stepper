//
//  StepperDesignSystem.swift
//  Stepper
//
//  Kinetic Circadian Native Apple HIG Design System:
//  - 4-appearance Asset Catalog colorsets (Light, Dark, High-Contrast Light, High-Contrast Dark)
//  - Surface-elevation dark-mode discipline (no black drop shadows in dark mode)
//  - Machined Titanium Step Ring (Dynamic Type, Reduce Motion, honest zero-step state)
//  - Wayfinder Compass (live CLHeading with waiting state when heading is unavailable)
//

import SwiftUI

enum StepperAppearanceMode: String, CaseIterable, Identifiable {
    case auto
    case daylight
    case oledNight

    var id: String { rawValue }

    var labelKey: LocalizedStringKey {
        switch self {
        case .auto: return "appearance.auto"
        case .daylight: return "appearance.daylight"
        case .oledNight: return "appearance.oledNight"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .auto: return nil
        case .daylight: return .light
        case .oledNight: return .dark
        }
    }
}

struct StepperPalette {
    let isDark: Bool

    init(isDark: Bool = false) {
        self.isDark = isDark
    }

    // 4-Appearance Asset Catalog Brand & Semantic Tokens
    static let coral = Color("StepperCoral")
    static let coralFill = Color("StepperCoralFill")
    static let coralGlow = Color("StepperCoralGlow")
    static let emerald = Color("StepperEmerald")
    static let emeraldFill = Color("StepperEmeraldFill")
    static let wayfinderBlue = Color("StepperWayfinderBlue")
    static let wayfinderBlueFill = Color("StepperWayfinderBlueFill")
    static let amber = Color("StepperAmber")
    static let lavender = Color("StepperLavender")
    static let pastelOat = Color("StepperPastelOat")
    static let destructive = Color("StepperDestructive")

    /// Translucent tint opacity for pills/badges carrying same-hue accent text.
    /// Verified >= 4.5:1 WCAG AA normal contrast on `#FFFFFF` (Light) and `#13161E` (Dark).
    static func pillTintOpacity(for colorScheme: ColorScheme, isDestructive: Bool = false) -> Double {
        if isDestructive {
            return colorScheme == .dark ? 0.16 : 0.07
        }
        return colorScheme == .dark ? 0.16 : 0.08
    }

    static let canvasColor = Color("StepperCanvas")
    static let surfaceColor = Color("StepperSurface")
    static let surfaceElevatedColor = Color("StepperSurfaceElevated")
    static let textPrimaryColor = Color("StepperTextPrimary")
    static let textSecondaryColor = Color("StepperTextSecondary")
    static let borderColor = Color("StepperBorder")

    var canvas: Color { Self.canvasColor }
    var cardSurface: Color { Self.surfaceColor }
    var subtleSurface: Color { Self.surfaceElevatedColor }
    var primaryText: Color { Self.textPrimaryColor }
    var secondaryText: Color { Self.textSecondaryColor }
    var cardBorder: Color { Self.borderColor }

    /// Soft elevation shadow in Daylight mode; strictly `.clear` in Dark/OLED mode.
    var shadowColor: Color {
        isDark ? .clear : Color(red: 0.05, green: 0.07, blue: 0.09).opacity(0.06)
    }
}

struct StepperCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 24
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        let isDark = (colorScheme == .dark)
        let p = StepperPalette(isDark: isDark)

        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(p.cardSurface)
                    .shadow(
                        color: p.shadowColor,
                        radius: isDark ? 0 : 12,
                        x: 0,
                        y: isDark ? 0 : 6
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(p.cardBorder, lineWidth: 1)
            )
    }
}

extension View {
    func stepperCard(cornerRadius: CGFloat = 24, padding: CGFloat = 16) -> some View {
        modifier(StepperCardModifier(cornerRadius: cornerRadius, padding: padding))
    }

    /// Applies native iOS 26 Liquid Glass to floating map controls, falling back to
    /// `.ultraThinMaterial` with a semantic hairline border on iOS 18–25.
    @ViewBuilder
    func stepperMapGlass<S: InsettableShape>(in shape: S, interactive: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(StepperPalette.borderColor, lineWidth: 1))
        }
    }
}

/// Groups sibling Liquid Glass map controls inside `GlassEffectContainer` on iOS 26+.
struct StepperGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

// MARK: - Machined Titanium Step Ring

struct TitaniumStepRingView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var dynamicScaleMetric: CGFloat = 100

    let steps: Int
    let goal: Int
    var size: CGFloat = 148

    @State private var animatedProgress: Double

    init(steps: Int, goal: Int, size: CGFloat = 148) {
        self.steps = steps
        self.goal = goal
        self.size = size
        _animatedProgress = State(initialValue: Self.computeProgress(steps: steps, goal: goal))
    }

    private static func computeProgress(steps: Int, goal: Int) -> Double {
        guard goal > 0, steps > 0 else { return 0 }
        return min(max(Double(steps) / Double(goal), 0), 1.0)
    }

    private var effectiveSize: CGFloat {
        let factor = min(1.38, max(1.0, dynamicScaleMetric / 100.0))
        return size * factor
    }

    private var targetProgress: Double {
        Self.computeProgress(steps: steps, goal: goal)
    }

    private var pct: Int {
        guard goal > 0, steps > 0 else { return 0 }
        return Int((Double(steps) / Double(goal) * 100.0).rounded())
    }

    private var hasProgress: Bool {
        steps > 0 && (animatedProgress > 0.001 || targetProgress > 0.001)
    }

    var body: some View {
        let isDark = (colorScheme == .dark)
        let p = StepperPalette(isDark: isDark)
        let ringSize = effectiveSize
        let ringWidth = ringSize * 0.105

        ZStack {
            // Outer machined titanium bezel
            Circle()
                .fill(
                    LinearGradient(
                        colors: isDark
                            ? [Color(white: 0.22), Color(white: 0.11), Color(white: 0.18)]
                            : [Color(white: 0.99), Color(white: 0.88), Color(white: 0.96)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(
                    color: isDark ? .clear : StepperPalette.coral.opacity(0.14),
                    radius: isDark ? 0 : 12,
                    x: 0,
                    y: isDark ? 0 : 5
                )

            // Recessed dial face
            Circle()
                .fill(
                    RadialGradient(
                        colors: isDark
                            ? [StepperPalette.surfaceElevatedColor, StepperPalette.canvasColor]
                            : [Color.white, StepperPalette.surfaceElevatedColor],
                        center: .center,
                        startRadius: 4,
                        endRadius: ringSize * 0.45
                    )
                )
                .padding(ringWidth * 0.34)

            // Recessed progress trough
            Circle()
                .stroke(
                    isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.065),
                    lineWidth: ringWidth
                )
                .padding(ringWidth * 0.95)

            // Active progress arc & specular bead (hidden cleanly when steps == 0)
            if hasProgress {
                Circle()
                    .trim(from: 0, to: animatedProgress)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [
                                StepperPalette.coral,
                                StepperPalette.coralGlow,
                                StepperPalette.amber,
                                StepperPalette.coral
                            ]),
                            center: .center,
                            startAngle: .degrees(-90),
                            endAngle: .degrees(270)
                        ),
                        style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .padding(ringWidth * 0.95)
                    .shadow(color: isDark ? .clear : StepperPalette.coral.opacity(0.35), radius: isDark ? 0 : 6)

                GeometryReader { geo in
                    let r = (min(geo.size.width, geo.size.height) - ringWidth * 1.9) * 0.5
                    let angle = -Double.pi / 2 + animatedProgress * 2 * Double.pi
                    let cx = geo.size.width * 0.5 + CGFloat(cos(angle)) * r
                    let cy = geo.size.height * 0.5 + CGFloat(sin(angle)) * r
                    Circle()
                        .fill(Color.white)
                        .frame(width: ringWidth * 0.52, height: ringWidth * 0.52)
                        .overlay(Circle().stroke(StepperPalette.coral, lineWidth: 2))
                        .position(x: cx, y: cy)
                }
            }

            // Tabular numeric readout
            VStack(spacing: 1) {
                Text("\(pct)%")
                    .font(.caption.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(StepperPalette.coral)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)

                Text(steps.formatted(.number.grouping(.automatic).locale(locale)))
                    .font(.title2.weight(.heavy))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                    .monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .minimumScaleFactor(0.55)
                    .lineLimit(1)

                Text("ring.ofGoal \(goal.formatted(.number.grouping(.automatic).locale(locale)))")
                    .font(.caption.weight(.medium))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.secondaryText)
                    .monospacedDigit()
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
            }
            .padding(.horizontal, ringWidth * 1.45)
        }
        .frame(width: ringSize, height: ringSize)
        .onAppear {
            let syncImmediately = animatedProgress == 0 && targetProgress > 0
            updateProgress(animated: !reduceMotion && !syncImmediately)
        }
        .onChange(of: targetProgress) { oldValue, newValue in
            let syncImmediately = oldValue == 0 && newValue > 0 && animatedProgress == 0
            updateProgress(animated: !reduceMotion && !syncImmediately)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("ring.accessibility \(steps) \(goal) \(pct)"))
    }

    private func updateProgress(animated: Bool) {
        if animated {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                animatedProgress = targetProgress
            }
        } else {
            animatedProgress = targetProgress
        }
    }
}

// MARK: - Wayfinder Compass

struct WayfinderCompassView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .caption) private var compassScaleMetric: CGFloat = 100

    var headingDegrees: Double?
    var size: CGFloat = 54

    private var effectiveSize: CGFloat {
        let factor = min(1.32, max(1.0, compassScaleMetric / 100.0))
        return size * factor
    }

    private var normalizedHeading: Double? {
        guard let headingDegrees, headingDegrees.isFinite else { return nil }
        return ((headingDegrees.truncatingRemainder(dividingBy: 360)) + 360)
            .truncatingRemainder(dividingBy: 360)
    }

    private var cardinalKey: LocalizedStringKey {
        guard let deg = normalizedHeading else { return "compass.waiting" }
        let keys: [LocalizedStringKey] = [
            "compass.n", "compass.ne", "compass.e", "compass.se",
            "compass.s", "compass.sw", "compass.w", "compass.nw"
        ]
        let idx = Int((deg + 22.5) / 45.0) % 8
        return keys[idx]
    }

    var body: some View {
        let isDark = (colorScheme == .dark)
        let dialSize = effectiveSize

        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.22, green: 0.24, blue: 0.28), Color(red: 0.08, green: 0.09, blue: 0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.45), Color.white.opacity(0.10)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.5
                            )
                    )
                    .shadow(color: isDark ? .clear : Color.black.opacity(0.24), radius: isDark ? 0 : 6, x: 0, y: isDark ? 0 : 3)

                ForEach(0..<12, id: \.self) { i in
                    Rectangle()
                        .fill(i % 3 == 0 ? Color.white.opacity(0.85) : Color.white.opacity(0.28))
                        .frame(width: i % 3 == 0 ? 1.5 : 1, height: i % 3 == 0 ? 5 : 3)
                        .offset(y: -(dialSize * 0.39))
                        .rotationEffect(.degrees(Double(i) * 30))
                }

                if let deg = normalizedHeading {
                    ZStack {
                        Path { path in
                            path.move(to: CGPoint(x: dialSize * 0.5, y: dialSize * 0.17))
                            path.addLine(to: CGPoint(x: dialSize * 0.44, y: dialSize * 0.5))
                            path.addLine(to: CGPoint(x: dialSize * 0.56, y: dialSize * 0.5))
                            path.closeSubpath()
                        }
                        .fill(StepperPalette.coral)

                        Path { path in
                            path.move(to: CGPoint(x: dialSize * 0.5, y: dialSize * 0.83))
                            path.addLine(to: CGPoint(x: dialSize * 0.44, y: dialSize * 0.5))
                            path.addLine(to: CGPoint(x: dialSize * 0.56, y: dialSize * 0.5))
                            path.closeSubpath()
                        }
                        .fill(Color.white.opacity(0.55))

                        Circle()
                            .fill(Color.white)
                            .frame(width: 5, height: 5)
                    }
                    .rotationEffect(.degrees(-deg))
                    .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8), value: deg)
                } else {
                    Image(systemName: "location.north.circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.72))
                }
            }
            .frame(width: dialSize, height: dialSize)

            HStack(spacing: 3) {
                Text(cardinalKey)
                if let deg = normalizedHeading {
                    Text("\(Int(deg.rounded()))°")
                }
            }
            .font(.caption2.weight(.bold))
            .fontDesign(.rounded)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.62), in: Capsule())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: Text {
        if let deg = normalizedHeading {
            return Text("compass.accessibility.heading \(Int(deg.rounded()))")
        }
        return Text("compass.accessibility.waiting")
    }
}
