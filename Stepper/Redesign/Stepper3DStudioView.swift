//
//  Stepper3DStudioView.swift
//  Stepper
//
//  Thread-safe, battery-aware SceneKit PBR 3D Engine:
//  - Render-thread safe animation state via OSAllocatedUnfairLock (never blocks or touches MainActor)
//  - Off-main USDZ loading & node caching via Stepper3DAssetCache + clean 2D fallback
//  - Proper dismantleUIView cleanup + adaptive FPS (0 inactive/background/ReduceMotion, 30 idle, 60 dragging)
//  - 2X MSAA, wantsHDR = false for thermal & battery discipline
//

import os
@preconcurrency import SceneKit
import SwiftUI

// MARK: - Studio Lighting & Animation Utilities

private enum Stepper3DSceneHelpers {
    static func installStudioLights(in scene: SCNScene, isCharacter: Bool) {
        let keyNode = SCNNode()
        keyNode.light = SCNLight()
        keyNode.light?.type = .directional
        keyNode.light?.color = UIColor(red: 1.0, green: 0.965, blue: 0.92, alpha: 1.0)
        keyNode.light?.intensity = isCharacter ? 980 : 900
        keyNode.position = SCNVector3(2.8, 4.0, 3.6)
        keyNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(keyNode)

        let fillNode = SCNNode()
        fillNode.light = SCNLight()
        fillNode.light?.type = .directional
        fillNode.light?.color = UIColor(red: 0.84, green: 0.91, blue: 1.0, alpha: 1.0)
        fillNode.light?.intensity = isCharacter ? 500 : 420
        fillNode.position = SCNVector3(-3.4, 1.6, 2.4)
        fillNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(fillNode)

        let rimNode = SCNNode()
        rimNode.light = SCNLight()
        rimNode.light?.type = .directional
        rimNode.light?.color = UIColor(red: 1.0, green: 0.74, blue: 0.60, alpha: 1.0)
        rimNode.light?.intensity = isCharacter ? 600 : 680
        rimNode.position = SCNVector3(-1.5, 2.8, -3.5)
        rimNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(rimNode)

        let ambientNode = SCNNode()
        ambientNode.light = SCNLight()
        ambientNode.light?.type = .ambient
        ambientNode.light?.color = UIColor(red: 0.94, green: 0.96, blue: 1.0, alpha: 1.0)
        ambientNode.light?.intensity = isCharacter ? 440 : 340
        scene.rootNode.addChildNode(ambientNode)
    }
}

// MARK: - 3D Running Sneaker Stage

enum Sneaker3DMode: Sendable {
    case hero   // Full 360° draggable showcase + tap hop (Today HUD)
    case gait   // Side-profile heel-to-toe stride rollover (Progress Biomechanics)
    case mini   // Compact showcase icon (Profile & Widgets sheet)
}

struct Sneaker3DView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var mode: Sneaker3DMode = .hero
    var hopTrigger: Int = 0
    var isVisible: Bool = true
    var onTap: (() -> Void)?

    @State private var loadFailed = false
    @State private var isLoaded = false
    @State private var accessibilityHopCount = 0

    private var shouldAnimate: Bool {
        scenePhase == .active && isVisible && !reduceMotion
    }

    var body: some View {
        if loadFailed {
            fallbackView
        } else {
            ZStack {
                if !isLoaded {
                    ZStack {
                        Circle()
                            .fill(StepperPalette.coral.opacity(0.08))
                            .padding(mode == .gait ? 8 : 14)
                        Image(systemName: mode == .gait ? "figure.walk.motion" : "shoeprints.fill")
                            .font(mode == .mini ? .title3.weight(.semibold) : .title.weight(.semibold))
                            .foregroundStyle(StepperPalette.coral.opacity(0.45))
                    }
                    .accessibilityHidden(true)
                }

                SneakerSCNRepresentable(
                    mode: mode,
                    hopTrigger: hopTrigger + accessibilityHopCount,
                    isForegroundActive: scenePhase == .active && isVisible,
                    reduceMotion: reduceMotion,
                    onTap: onTap,
                    onLoaded: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            isLoaded = true
                        }
                    },
                    onLoadFailure: { loadFailed = true }
                )
                .opacity(isLoaded ? 1 : 0)
            }
            .accessibilityLabel(Text("sneaker3d.accessibility"))
            .accessibilityHint(mode == .hero ? Text("sneaker3d.accessibility.hint") : Text(""))
            .accessibilityAddTraits(mode == .hero ? .isButton : [])
            .accessibilityAction {
                guard mode == .hero else { return }
                accessibilityHopCount += 1
                if reduceMotion {
                    StepperHaptics.impact(.light)
                }
                onTap?()
            }
        }
    }

    private var fallbackView: some View {
        ZStack {
            Circle()
                .fill(StepperPalette.coral.opacity(0.14))
                .padding(12)
            Image(systemName: mode == .gait ? "figure.walk.motion" : "shoeprints.fill")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(StepperPalette.coral)
        }
        .accessibilityLabel(Text("sneaker3d.accessibility"))
        .onTapGesture {
            if mode == .hero {
                StepperHaptics.impact(.light)
                onTap?()
            }
        }
    }
}

private struct SneakerRenderState: Sendable {
    let mode: Sneaker3DMode
    var yaw: Float
    var pitch: Float
    var velYaw: Float = 0
    var hopEnergy: Float = 0
    var isDragging: Bool = false
    var isPaused: Bool = false

    init(mode: Sneaker3DMode) {
        self.mode = mode
        switch mode {
        case .hero:
            self.yaw = -0.52
            self.pitch = 0.22
        case .gait:
            self.yaw = 0.0
            self.pitch = 0.08
        case .mini:
            self.yaw = -0.46
            self.pitch = 0.24
        }
    }
}

private struct SneakerSCNRepresentable: UIViewRepresentable {
    let mode: Sneaker3DMode
    let hopTrigger: Int
    let isForegroundActive: Bool
    let reduceMotion: Bool
    let onTap: (() -> Void)?
    let onLoaded: () -> Void
    let onLoadFailure: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(mode: mode, onTap: onTap)
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.antialiasingMode = .multisampling2X
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false

        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        Stepper3DSceneHelpers.installStudioLights(in: scene, isCharacter: false)

        let camNode = SCNNode()
        let cam = SCNCamera()
        cam.fieldOfView = mode == .gait ? 27 : 29
        cam.zNear = 0.05
        cam.zFar = 30
        cam.wantsHDR = false
        camNode.camera = cam

        switch mode {
        case .hero:
            camNode.position = SCNVector3(0, 0.14, 1.88)
        case .gait:
            camNode.position = SCNVector3(0, 0.04, 1.56)
        case .mini:
            camNode.position = SCNVector3(0, 0.14, 1.72)
        }
        camNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camNode)

        let pivot = SCNNode()
        scene.rootNode.addChildNode(pivot)

        context.coordinator.attach(view: view, pivot: pivot)
        context.coordinator.applyPlaybackPolicy(
            foregroundActive: isForegroundActive,
            reduceMotion: reduceMotion
        )

        if mode == .hero {
            let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
            let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
            view.addGestureRecognizer(pan)
            view.addGestureRecognizer(tap)
        }

        view.scene = scene
        view.delegate = context.coordinator

        context.coordinator.startAssetLoad(onLoaded: onLoaded, onFailure: onLoadFailure)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.applyPlaybackPolicy(
            foregroundActive: isForegroundActive,
            reduceMotion: reduceMotion
        )
        if context.coordinator.lastHopTrigger != hopTrigger {
            context.coordinator.lastHopTrigger = hopTrigger
            if !reduceMotion {
                context.coordinator.triggerHop()
            }
        }
    }

    static func dismantleUIView(_ uiView: SCNView, coordinator: Coordinator) {
        coordinator.teardown(view: uiView)
    }

    final class Coordinator: NSObject, SCNSceneRendererDelegate {
        private let renderState: OSAllocatedUnfairLock<SneakerRenderState>
        private let pivotBox = OSAllocatedUnfairLock<ClonedSCNNodeBox?>(initialState: nil)
        private weak var scnView: SCNView?
        private var loadTask: Task<Void, Never>?
        private var foregroundActive: Bool = true
        private var reduceMotion: Bool = false
        let onTap: (() -> Void)?
        var lastHopTrigger: Int = 0

        init(mode: Sneaker3DMode, onTap: (() -> Void)?) {
            self.renderState = OSAllocatedUnfairLock(initialState: SneakerRenderState(mode: mode))
            self.onTap = onTap
        }

        @MainActor
        func attach(view: SCNView, pivot: SCNNode) {
            scnView = view
            pivotBox.withLock { $0 = ClonedSCNNodeBox(node: pivot) }
            let initial = renderState.withLock { ($0.pitch, $0.yaw) }
            pivot.eulerAngles = SCNVector3(initial.0, initial.1, 0)
        }

        @MainActor
        func startAssetLoad(onLoaded: @escaping () -> Void, onFailure: @escaping () -> Void) {
            loadTask?.cancel()
            loadTask = Task { @MainActor [weak self] in
                let loaded = await Stepper3DAssetCache.shared.clonedNode(
                    named: "stepper_sneaker_3d",
                    targetSpan: 1.0,
                    isCharacter: false
                )
                guard !Task.isCancelled, let self else { return }
                guard let loaded else {
                    onFailure()
                    return
                }
                if let pivot = self.pivotBox.withLock({ $0?.node }) {
                    pivot.addChildNode(loaded.node)
                    self.scnView?.setNeedsDisplay()
                    onLoaded()
                }
            }
        }

        @MainActor
        func applyPlaybackPolicy(foregroundActive: Bool, reduceMotion: Bool) {
            self.foregroundActive = foregroundActive
            self.reduceMotion = reduceMotion
            let dragging = renderState.withLock { $0.isDragging }
            let shouldPlay = foregroundActive && (!reduceMotion || dragging)
            renderState.withLock { $0.isPaused = !shouldPlay }

            guard let view = scnView else { return }
            if shouldPlay {
                view.preferredFramesPerSecond = dragging ? 60 : 30
                view.rendersContinuously = true
                view.isPlaying = true
            } else {
                view.isPlaying = false
                view.rendersContinuously = false
                view.preferredFramesPerSecond = 0
            }
        }

        @MainActor
        func teardown(view: SCNView) {
            loadTask?.cancel()
            loadTask = nil
            renderState.withLock { $0.isPaused = true }
            view.isPlaying = false
            view.rendersContinuously = false
            view.preferredFramesPerSecond = 0
            view.delegate = nil
            view.scene = nil
            pivotBox.withLock { $0 = nil }
            scnView = nil
        }

        @MainActor
        func triggerHop() {
            renderState.withLock { state in
                state.hopEnergy = 1.0
                state.velYaw = 0.06
            }
            StepperHaptics.impact(.light)
        }

        @MainActor
        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            let delta = gesture.translation(in: gesture.view)
            gesture.setTranslation(.zero, in: gesture.view)

            switch gesture.state {
            case .began:
                renderState.withLock { $0.isDragging = true }
                applyPlaybackPolicy(foregroundActive: foregroundActive, reduceMotion: reduceMotion)
            case .changed:
                renderState.withLock { state in
                    state.yaw += Float(delta.x) * 0.015
                    state.pitch = max(-0.45, min(0.75, state.pitch + Float(delta.y) * 0.010))
                    state.velYaw = Float(delta.x) * 0.004
                }
            default:
                renderState.withLock { $0.isDragging = false }
                applyPlaybackPolicy(foregroundActive: foregroundActive, reduceMotion: reduceMotion)
            }
        }

        @MainActor
        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            if !reduceMotion {
                triggerHop()
            } else {
                StepperHaptics.impact(.light)
            }
            onTap?()
        }

        nonisolated func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
            guard let pivot = pivotBox.withLock({ $0?.node }) else { return }
            let t = Float(time)

            let transform: (SCNVector3, SCNVector3)? = renderState.withLock { state in
                guard !state.isPaused else { return nil }
                switch state.mode {
                case .hero:
                    if !state.isDragging {
                        state.velYaw *= 0.93
                        state.yaw += state.velYaw + 0.0042
                        state.pitch += (0.22 - state.pitch) * 0.04
                    }
                    state.hopEnergy *= 0.88
                    let hoverY = sin(t * 2.1) * 0.022 + state.hopEnergy * 0.11
                    let rollZ = sin(t * 1.45) * 0.032 + state.hopEnergy * 0.14
                    return (SCNVector3(0, hoverY, 0), SCNVector3(state.pitch, state.yaw, rollZ))

                case .gait:
                    let phase = t * 2.55
                    let stridePitch = sin(phase) * 0.22
                    let lift = max(0, sin(phase - 1.15)) * 0.075
                    return (SCNVector3(0, -0.02 + lift, 0), SCNVector3(0.08, sin(t * 0.9) * 0.06, -stridePitch))

                case .mini:
                    let swayYaw: Float = -0.44 + sin(t * 1.15) * 0.38
                    return (SCNVector3(0, sin(t * 2.0) * 0.02, 0), SCNVector3(0.24, swayYaw, 0))
                }
            }

            if let (pos, euler) = transform {
                pivot.position = pos
                pivot.eulerAngles = euler
            }
        }
    }
}

// MARK: - 3D Rigged Animated Mascot Stage

enum MaxPose: String, Sendable {
    case today    = "stepper_max_3d"
    case walk     = "stepper_max_walk_run"
    case progress = "stepper_max_progress_coach"
    case profile  = "stepper_max_profile_thumbsup"

    var defaultYaw: Float {
        switch self {
        case .today: return 0.16
        case .walk: return 0.42
        case .progress: return -0.18
        case .profile: return 0.14
        }
    }

    var fallbackSymbol: String {
        switch self {
        case .today: return "figure.walk"
        case .walk: return "figure.run"
        case .progress: return "figure.strengthtraining.traditional"
        case .profile: return "hand.thumbsup.fill"
        }
    }
}

struct MaxMascot3DView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var pose: MaxPose = .today
    var interactive: Bool = true
    var isVisible: Bool = true

    @State private var loadFailed = false
    @State private var isLoaded = false

    var body: some View {
        if loadFailed {
            ZStack {
                Circle()
                    .fill(StepperPalette.coral.opacity(0.14))
                    .padding(10)
                Image(systemName: pose.fallbackSymbol)
                    .font(.title.weight(.bold))
                    .foregroundStyle(StepperPalette.coral)
            }
            .accessibilityHidden(true)
        } else {
            ZStack {
                if !isLoaded {
                    ZStack {
                        Circle()
                            .fill(StepperPalette.coral.opacity(0.08))
                            .padding(12)
                        Image(systemName: pose.fallbackSymbol)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(StepperPalette.coral.opacity(0.45))
                    }
                    .accessibilityHidden(true)
                }

                MaxMascotSCNRepresentable(
                    pose: pose,
                    interactive: interactive,
                    isForegroundActive: scenePhase == .active && isVisible,
                    reduceMotion: reduceMotion,
                    onLoaded: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            isLoaded = true
                        }
                    },
                    onLoadFailure: { loadFailed = true }
                )
                .opacity(isLoaded ? 1 : 0)
            }
            .accessibilityHidden(true)
        }
    }
}

private struct MaxRenderState: Sendable {
    var yaw: Float
    var velYaw: Float = 0
    var hopEnergy: Float = 0
    var isDragging: Bool = false
    var isPaused: Bool = false
}

private struct MaxMascotSCNRepresentable: UIViewRepresentable {
    let pose: MaxPose
    let interactive: Bool
    let isForegroundActive: Bool
    let reduceMotion: Bool
    let onLoaded: () -> Void
    let onLoadFailure: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(pose: pose)
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.antialiasingMode = .multisampling2X
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false

        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        Stepper3DSceneHelpers.installStudioLights(in: scene, isCharacter: true)

        let camNode = SCNNode()
        let cam = SCNCamera()
        cam.fieldOfView = 27
        cam.zNear = 0.1
        cam.zFar = 40
        cam.wantsHDR = false
        camNode.camera = cam
        camNode.position = SCNVector3(0, 0.10, 3.65)
        camNode.look(at: SCNVector3(0, 0.02, 0))
        scene.rootNode.addChildNode(camNode)

        let pivot = SCNNode()
        scene.rootNode.addChildNode(pivot)

        context.coordinator.attach(view: view, pivot: pivot)
        context.coordinator.applyPlaybackPolicy(
            foregroundActive: isForegroundActive,
            reduceMotion: reduceMotion
        )

        if interactive {
            let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
            let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
            view.addGestureRecognizer(pan)
            view.addGestureRecognizer(tap)
        }

        view.scene = scene
        view.delegate = context.coordinator

        context.coordinator.startAssetLoad(onLoaded: onLoaded, onFailure: onLoadFailure)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.applyPlaybackPolicy(
            foregroundActive: isForegroundActive,
            reduceMotion: reduceMotion
        )
    }

    static func dismantleUIView(_ uiView: SCNView, coordinator: Coordinator) {
        coordinator.teardown(view: uiView)
    }

    final class Coordinator: NSObject, SCNSceneRendererDelegate {
        private let pose: MaxPose
        private let renderState: OSAllocatedUnfairLock<MaxRenderState>
        private let pivotBox = OSAllocatedUnfairLock<ClonedSCNNodeBox?>(initialState: nil)
        private weak var scnView: SCNView?
        private var loadTask: Task<Void, Never>?
        private var foregroundActive: Bool = true
        private var reduceMotion: Bool = false

        init(pose: MaxPose) {
            self.pose = pose
            self.renderState = OSAllocatedUnfairLock(initialState: MaxRenderState(yaw: pose.defaultYaw))
        }

        @MainActor
        func attach(view: SCNView, pivot: SCNNode) {
            scnView = view
            pivotBox.withLock { $0 = ClonedSCNNodeBox(node: pivot) }
            pivot.eulerAngles = SCNVector3(0, pose.defaultYaw, 0)
        }

        @MainActor
        func startAssetLoad(onLoaded: @escaping () -> Void, onFailure: @escaping () -> Void) {
            loadTask?.cancel()
            let assetName = pose.rawValue
            loadTask = Task { @MainActor [weak self] in
                let loaded = await Stepper3DAssetCache.shared.clonedNode(
                    named: assetName,
                    targetSpan: 1.70,
                    isCharacter: true
                )
                guard !Task.isCancelled, let self else { return }
                guard let loaded else {
                    onFailure()
                    return
                }
                if let pivot = self.pivotBox.withLock({ $0?.node }) {
                    pivot.addChildNode(loaded.node)
                    self.scnView?.setNeedsDisplay()
                    onLoaded()
                }
            }
        }

        @MainActor
        func applyPlaybackPolicy(foregroundActive: Bool, reduceMotion: Bool) {
            self.foregroundActive = foregroundActive
            self.reduceMotion = reduceMotion
            let dragging = renderState.withLock { $0.isDragging }
            let shouldPlay = foregroundActive && (!reduceMotion || dragging)
            renderState.withLock { $0.isPaused = !shouldPlay }

            guard let view = scnView else { return }
            if shouldPlay {
                view.preferredFramesPerSecond = dragging ? 60 : 30
                view.rendersContinuously = true
                view.isPlaying = true
            } else {
                view.isPlaying = false
                view.rendersContinuously = false
                view.preferredFramesPerSecond = 0
            }
        }

        @MainActor
        func teardown(view: SCNView) {
            loadTask?.cancel()
            loadTask = nil
            renderState.withLock { $0.isPaused = true }
            view.isPlaying = false
            view.rendersContinuously = false
            view.preferredFramesPerSecond = 0
            view.delegate = nil
            view.scene = nil
            pivotBox.withLock { $0 = nil }
            scnView = nil
        }

        @MainActor
        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            let delta = gesture.translation(in: gesture.view)
            gesture.setTranslation(.zero, in: gesture.view)
            switch gesture.state {
            case .began:
                renderState.withLock { $0.isDragging = true }
                applyPlaybackPolicy(foregroundActive: foregroundActive, reduceMotion: reduceMotion)
            case .changed:
                renderState.withLock { state in
                    state.yaw += Float(delta.x) * 0.018
                    state.velYaw = Float(delta.x) * 0.005
                }
            default:
                renderState.withLock { $0.isDragging = false }
                applyPlaybackPolicy(foregroundActive: foregroundActive, reduceMotion: reduceMotion)
            }
        }

        @MainActor
        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            if !reduceMotion {
                renderState.withLock { state in
                    state.hopEnergy = 1.0
                    state.velYaw = 0.08
                }
            }
            StepperHaptics.impact(.medium)
        }

        nonisolated func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
            guard let pivot = pivotBox.withLock({ $0?.node }) else { return }
            let t = Float(time)

            let transform: (SCNVector3, SCNVector3)? = renderState.withLock { state in
                guard !state.isPaused else { return nil }
                if !state.isDragging {
                    state.velYaw *= 0.92
                    state.yaw += state.velYaw
                }
                state.hopEnergy *= 0.87
                let breatheY = sin(t * 2.1) * 0.018
                let aliveSway = sin(t * 1.15) * 0.14
                return (SCNVector3(0, breatheY + state.hopEnergy * 0.16, 0), SCNVector3(0, state.yaw + aliveSway, 0))
            }

            if let (pos, euler) = transform {
                pivot.position = pos
                pivot.eulerAngles = euler
            }
        }
    }
}

// MARK: - Reusable Max Guide Card

struct MaxGuideCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let badgeKey: LocalizedStringKey
    let tipKeys: [LocalizedStringKey]
    let pose: MaxPose
    var isVisible: Bool = true

    @State private var tipIndex: Int = 0
    @AppStorage private var isDismissed: Bool

    init(
        badgeKey: LocalizedStringKey,
        tipKeys: [LocalizedStringKey],
        pose: MaxPose,
        isVisible: Bool = true
    ) {
        self.badgeKey = badgeKey
        self.tipKeys = tipKeys
        self.pose = pose
        self.isVisible = isVisible
        _isDismissed = AppStorage(wrappedValue: false, "stepper.guideDismissed.\(pose.rawValue)")
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        if !isDismissed {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 12) {
                        mascotStage
                        guideTextColumn(palette: p)
                    }
                } else {
                    HStack(spacing: 12) {
                        mascotStage
                        guideTextColumn(palette: p)
                    }
                }
            }
            .stepperCard(cornerRadius: 24, padding: 14)
        }
    }

    private var mascotStage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [
                            StepperPalette.coral.opacity(colorScheme == .dark ? 0.20 : 0.10),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 6,
                        endRadius: 56
                    )
                )
            MaxMascot3DView(pose: pose, interactive: true, isVisible: isVisible)
                .frame(width: 92, height: 112)
        }
        .frame(width: 92, height: 112)
    }

    private func guideTextColumn(palette p: StepperPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(badgeKey)
                    .font(.caption.weight(.heavy))
                    .fontDesign(.rounded)
                    .tracking(0.4)
                    .foregroundStyle(StepperPalette.coral)
                Spacer()
                Button {
                    StepperHaptics.impact(.light)
                    if reduceMotion {
                        isDismissed = true
                    } else {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            isDismissed = true
                        }
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(p.secondaryText)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("guide.dismiss"))
            }

            if !tipKeys.isEmpty {
                Text(tipKeys[tipIndex % tipKeys.count])
                    .font(.footnote.weight(.medium))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
            }

            HStack {
                HStack(spacing: 4) {
                    ForEach(tipKeys.indices, id: \.self) { idx in
                        Capsule()
                            .fill(idx == tipIndex ? StepperPalette.coral : p.secondaryText.opacity(0.28))
                            .frame(width: idx == tipIndex ? 16 : 5, height: 5)
                    }
                }
                .accessibilityHidden(true)

                Spacer()

                if tipKeys.count > 1 {
                    Button {
                        StepperHaptics.impact(.light)
                        if reduceMotion {
                            tipIndex = (tipIndex + 1) % tipKeys.count
                        } else {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                tipIndex = (tipIndex + 1) % tipKeys.count
                            }
                        }
                    } label: {
                        Text("guide.next")
                            .font(.caption.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(StepperPalette.coral)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 34)
                            .background(
                                StepperPalette.coral.opacity(StepperPalette.pillTintOpacity(for: colorScheme)),
                                in: Capsule()
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
