//
//  StepperDesignSystem.swift
//  Stepper
//
//  Kinetic Circadian Native Apple HIG Design System:
//  - Daylight Outdoor (#F6F6F4 canvas, crisp white surfaces) & OLED Night (#090B10 canvas, #13161E matte cards)
//  - Machined Titanium 3D Step Ring (SF Pro Rounded tabular numerals + luminous tracking tip)
//  - Apple Watch Ultra Wayfinder Titanium Compass
//

import SwiftUI

enum StepperAppearanceMode: String, CaseIterable, Identifiable {
    case auto = "auto"
    case daylight = "daylight"
    case oledNight = "oledNight"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Авто"
        case .daylight: return "День"
        case .oledNight: return "Ночь OLED"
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

    static let coral = Color(red: 1.00, green: 0.353, blue: 0.173)          // #FF5A2C Kinetic Coral
    static let coralGlow = Color(red: 1.00, green: 0.455, blue: 0.255)      // #FF7441
    static let emerald = Color(red: 0.063, green: 0.725, blue: 0.506)       // #10B981 Athletic Emerald
    static let wayfinderBlue = Color(red: 0.00, green: 0.478, blue: 1.00)   // #007AFF Wayfinder Blue
    static let amber = Color(red: 0.984, green: 0.749, blue: 0.141)         // #FBBF24 Warm Amber
    static let lavender = Color(red: 0.655, green: 0.545, blue: 0.980)      // #A78BFA AI Coach
    static let pastelOat = Color(red: 0.937, green: 0.890, blue: 0.827)     // #EFE3D3

    var canvas: Color {
        isDark ? Color(red: 0.035, green: 0.043, blue: 0.063) : Color(red: 0.965, green: 0.965, blue: 0.957)
    }

    var cardSurface: Color {
        isDark ? Color(red: 0.078, green: 0.090, blue: 0.122) : Color.white
    }

    var subtleSurface: Color {
        isDark ? Color(red: 0.114, green: 0.129, blue: 0.169) : Color(red: 0.953, green: 0.957, blue: 0.965)
    }

    var primaryText: Color {
        isDark ? Color(red: 0.965, green: 0.973, blue: 0.988) : Color(red: 0.051, green: 0.067, blue: 0.090)
    }

    var secondaryText: Color {
        isDark ? Color(red: 0.580, green: 0.616, blue: 0.686) : Color(red: 0.431, green: 0.455, blue: 0.502)
    }

    var cardBorder: Color {
        isDark ? Self.pastelOat.opacity(0.14) : Color.black.opacity(0.06)
    }

    var shadowColor: Color {
        isDark ? Color.black.opacity(0.45) : Color(red: 0.05, green: 0.07, blue: 0.09).opacity(0.06)
    }
}

struct StepperCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = 24
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(p.cardSurface)
                    .shadow(color: p.shadowColor, radius: colorScheme == .dark ? 16 : 12, x: 0, y: 6)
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
}

// MARK: - Machined Titanium 3D Step Ring
struct TitaniumStepRingView: View {
    @Environment(\.colorScheme) private var colorScheme
    let steps: Int
    let goal: Int
    var size: CGFloat = 148

    @State private var animatedProgress: Double = 0

    private var targetProgress: Double {
        guard goal > 0 else { return 0 }
        return min(max(Double(steps) / Double(goal), 0), 1.0)
    }

    private var pct: Int {
        guard goal > 0 else { return 0 }
        return Int((Double(steps) / Double(goal) * 100.0).rounded())
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        let ringWidth = size * 0.105

        ZStack {
            // Outer machined titanium bezel
            Circle()
                .fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color(white: 0.24), Color(white: 0.11), Color(white: 0.19)]
                            : [Color(white: 0.99), Color(white: 0.88), Color(white: 0.96)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: StepperPalette.coral.opacity(colorScheme == .dark ? 0.28 : 0.16), radius: 14, x: 0, y: 6)

            // Recessed dial face
            Circle()
                .fill(
                    RadialGradient(
                        colors: colorScheme == .dark
                            ? [Color(red: 0.11, green: 0.125, blue: 0.165), Color(red: 0.06, green: 0.07, blue: 0.095)]
                            : [Color.white, Color(red: 0.955, green: 0.960, blue: 0.972)],
                        center: .center,
                        startRadius: 4,
                        endRadius: size * 0.45
                    )
                )
                .padding(ringWidth * 0.34)

            // Recessed progress trough
            Circle()
                .stroke(
                    colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.065),
                    lineWidth: ringWidth
                )
                .padding(ringWidth * 0.95)

            // Luminous Kinetic Coral -> Amber active progress arc
            Circle()
                .trim(from: 0, to: max(0.015, animatedProgress))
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
                .shadow(color: StepperPalette.coral.opacity(0.45), radius: 8, x: 0, y: 0)

            // Specular tracking bead at arc tip
            GeometryReader { geo in
                let r = (min(geo.size.width, geo.size.height) - ringWidth * 1.9) * 0.5
                let angle = -Double.pi / 2 + max(0.015, animatedProgress) * 2 * Double.pi
                let cx = geo.size.width * 0.5 + CGFloat(cos(angle)) * r
                let cy = geo.size.height * 0.5 + CGFloat(sin(angle)) * r
                Circle()
                    .fill(Color.white)
                    .frame(width: ringWidth * 0.52, height: ringWidth * 0.52)
                    .overlay(Circle().stroke(StepperPalette.coral, lineWidth: 2))
                    .shadow(color: StepperPalette.coral.opacity(0.8), radius: 5)
                    .position(x: cx, y: cy)
            }

            // Tabular numeric readout
            VStack(spacing: 1) {
                Text("\(pct)%")
                    .font(.system(size: size * 0.088, weight: .bold, design: .rounded))
                    .foregroundStyle(StepperPalette.coral)
                    .monospacedDigit()
                Text(steps.formatted(.number.grouping(.automatic)))
                    .font(.system(size: size * 0.195, weight: .heavy, design: .rounded))
                    .foregroundStyle(p.primaryText)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("из \(goal.formatted(.number.grouping(.automatic)))")
                    .font(.system(size: size * 0.078, weight: .medium, design: .rounded))
                    .foregroundStyle(p.secondaryText)
                    .monospacedDigit()
            }
            .padding(.horizontal, ringWidth * 1.5)
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(.spring(response: 0.95, dampingFraction: 0.78)) {
                animatedProgress = targetProgress
            }
        }
        .onChange(of: steps) { _, _ in
            withAnimation(.spring(response: 0.65, dampingFraction: 0.8)) {
                animatedProgress = targetProgress
            }
        }
        .onChange(of: goal) { _, _ in
            withAnimation(.spring(response: 0.65, dampingFraction: 0.8)) {
                animatedProgress = targetProgress
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Шаги за сегодня: \(steps) из \(goal), выполнено \(pct) процентов")
    }
}

// MARK: - Apple Watch Ultra Machined Titanium Wayfinder Compass
struct WayfinderCompassView: View {
    var headingDegrees: Double
    var size: CGFloat = 54

    private var cardinalLabel: String {
        let dirs = ["С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З", "СЗ"]
        let idx = Int(((headingDegrees.truncatingRemainder(dividingBy: 360) + 360)
            .truncatingRemainder(dividingBy: 360) + 22.5) / 45.0) % 8
        return "\(dirs[idx]) \(Int(headingDegrees.rounded()))°"
    }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.22, green: 0.24, blue: 0.28), Color(red: 0.07, green: 0.08, blue: 0.11)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.45), Color.white.opacity(0.08)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.5
                            )
                    )
                    .shadow(color: .black.opacity(0.42), radius: 8, x: 0, y: 4)

                // Degree tick marks
                ForEach(0..<12, id: \.self) { i in
                    Rectangle()
                        .fill(i % 3 == 0 ? Color.white.opacity(0.85) : Color.white.opacity(0.28))
                        .frame(width: i % 3 == 0 ? 1.5 : 1, height: i % 3 == 0 ? 5 : 3)
                        .offset(y: -(size * 0.39))
                        .rotationEffect(.degrees(Double(i) * 30))
                }

                // Rotating compass needle
                ZStack {
                    Path { path in
                        path.move(to: CGPoint(x: size * 0.5, y: size * 0.17))
                        path.addLine(to: CGPoint(x: size * 0.44, y: size * 0.5))
                        path.addLine(to: CGPoint(x: size * 0.56, y: size * 0.5))
                        path.closeSubpath()
                    }
                    .fill(StepperPalette.coral)

                    Path { path in
                        path.move(to: CGPoint(x: size * 0.5, y: size * 0.83))
                        path.addLine(to: CGPoint(x: size * 0.44, y: size * 0.5))
                        path.addLine(to: CGPoint(x: size * 0.56, y: size * 0.5))
                        path.closeSubpath()
                    }
                    .fill(Color.white.opacity(0.55))

                    Circle()
                        .fill(Color.white)
                        .frame(width: 5, height: 5)
                }
                .rotationEffect(.degrees(-headingDegrees))
                .animation(.spring(response: 0.35, dampingFraction: 0.78), value: headingDegrees)
            }
            .frame(width: size, height: size)

            Text(cardinalLabel)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.ultraThinMaterial, in: Capsule())
        }
    }
}
