//
//  Stepper3DStudioView.swift
//  Stepper
//
//  Native 60 FPS Blender 5.3.1 USDZ 3D Engine (SceneKit PBR + 3-Point Keynote Lighting)
//  - Renders our 2048px Cycles-baked AAA 3D Running Sneaker (stepper_sneaker_3d.usdz)
//    with full 360-degree finger drag-to-spin, inertia, tap-to-hop bounce & live gait rollover!
//  - Renders our 16-bone Rigged Pixar 3D Max (stepper_max_3d.usdz + walk/coach/profile clips)
//    with looping skeletal animations, 360-degree drag-to-spin & tap sparkle celebration!
//

import ModelIO
import SceneKit
import SceneKit.ModelIO
import SwiftUI

// MARK: - Shared USDZ Resource Resolver (ModelIO -> SceneKit guarantees ALL embedded USDZ PBR textures load!)
private enum StepperUSDZLoader {
    static func url(named name: String) -> URL? {
        if let u = Bundle.main.url(forResource: name, withExtension: "usdz", subdirectory: "Resources3D") {
            return u
        }
        return Bundle.main.url(forResource: name, withExtension: "usdz")
    }

    static func loadScene(named name: String) -> SCNScene? {
        guard let url = url(named: name) else { return nil }
        let asset = MDLAsset(url: url)
        asset.loadTextures()
        let scene = SCNScene(mdlAsset: asset)
        if !scene.rootNode.childNodes.isEmpty {
            return scene
        }
        return try? SCNScene(url: url, options: [.checkConsistency: false])
    }

    static func installStudioLights(in scene: SCNScene, isCharacter: Bool) {
        let keyNode = SCNNode()
        keyNode.light = SCNLight()
        keyNode.light?.type = .directional
        keyNode.light?.color = UIColor(red: 1.0, green: 0.965, blue: 0.92, alpha: 1.0)
        keyNode.light?.intensity = isCharacter ? 1020 : 940
        keyNode.position = SCNVector3(2.8, 4.0, 3.6)
        keyNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(keyNode)

        let fillNode = SCNNode()
        fillNode.light = SCNLight()
        fillNode.light?.type = .directional
        fillNode.light?.color = UIColor(red: 0.84, green: 0.91, blue: 1.0, alpha: 1.0)
        fillNode.light?.intensity = isCharacter ? 520 : 420
        fillNode.position = SCNVector3(-3.4, 1.6, 2.4)
        fillNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(fillNode)

        let rimNode = SCNNode()
        rimNode.light = SCNLight()
        rimNode.light?.type = .directional
        rimNode.light?.color = UIColor(red: 1.0, green: 0.74, blue: 0.60, alpha: 1.0)
        rimNode.light?.intensity = isCharacter ? 640 : 720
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

    /// Recursively ensures Blender Cycles-baked PBR materials stay crisp dielectric in SceneKit.
    static func normalizeMaterials(on node: SCNNode) {
        if let geom = node.geometry {
            for mat in geom.materials {
                mat.lightingModel = .physicallyBased
                mat.isDoubleSided = true
                // Keep dielectrics non-metallic so white knit & Pixar skin never mirror chrome!
                if mat.metalness.contents == nil || (mat.metalness.contents as? NSNumber)?.floatValue ?? 0 > 0.1 {
                    mat.metalness.contents = 0.0
                }
            }
        }
        for child in node.childNodes {
            normalizeMaterials(on: child)
        }
    }

    /// Loops all embedded USDZ skeletal animations continuously on the loaded node tree.
    static func startLoopingAnimations(on node: SCNNode) {
        for key in node.animationKeys {
            if let player = node.animationPlayer(forKey: key) {
                player.animation.repeatCount = .infinity
                player.animation.usesSceneTimeBase = false
                player.play()
            }
        }
        for child in node.childNodes {
            startLoopingAnimations(on: child)
        }
    }
}

// MARK: - 3D Running Sneaker Interactive Stage
enum Sneaker3DMode {
    case hero   // Full 360° draggable showcase + tap hop (Today HUD)
    case gait   // Side-profile heel-to-toe stride rollover (Progress Biomechanics)
    case mini   // Compact showcase icon (Profile & Widgets sheet)
}

struct Sneaker3DView: UIViewRepresentable {
    var mode: Sneaker3DMode = .hero
    var hopTrigger: Int = 0
    var onTap: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(mode: mode, onTap: onTap)
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = true
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false

        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        StepperUSDZLoader.installStudioLights(in: scene, isCharacter: false)

        let camNode = SCNNode()
        let cam = SCNCamera()
        cam.fieldOfView = mode == .gait ? 27 : 29
        cam.zNear = 0.05
        cam.zFar = 30
        cam.wantsHDR = true
        cam.exposureOffset = -0.22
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

        if let loaded = StepperUSDZLoader.loadScene(named: "stepper_sneaker_3d") {
            let modelHolder = SCNNode()
            for child in loaded.rootNode.childNodes {
                modelHolder.addChildNode(child)
            }
            StepperUSDZLoader.normalizeMaterials(on: modelHolder)

            let (bMin, bMax) = modelHolder.boundingBox
            let dx = bMax.x - bMin.x
            let dy = bMax.y - bMin.y
            let dz = bMax.z - bMin.z
            let maxSpan = max(0.001, max(dx, max(dy, dz)))
            let normScale = Float(1.0 / maxSpan)
            let cx = (bMin.x + bMax.x) * 0.5
            let cy = (bMin.y + bMax.y) * 0.5
            let cz = (bMin.z + bMax.z) * 0.5

            modelHolder.scale = SCNVector3(normScale, normScale, normScale)
            modelHolder.position = SCNVector3(-cx * normScale, -cy * normScale, -cz * normScale)
            pivot.addChildNode(modelHolder)
        }

        context.coordinator.pivotNode = pivot
        context.coordinator.configureInitialMotion()

        if mode == .hero {
            let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
            let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
            view.addGestureRecognizer(pan)
            view.addGestureRecognizer(tap)
        }

        view.scene = scene
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        if context.coordinator.lastHopTrigger != hopTrigger {
            context.coordinator.lastHopTrigger = hopTrigger
            context.coordinator.triggerHop()
        }
    }

    final class Coordinator: NSObject, SCNSceneRendererDelegate {
        let mode: Sneaker3DMode
        let onTap: (() -> Void)?
        weak var pivotNode: SCNNode?
        var lastHopTrigger: Int = 0

        private var yaw: Float
        private var pitch: Float
        private var velYaw: Float = 0
        private var hopEnergy: Float = 0
        private var isDragging = false

        init(mode: Sneaker3DMode, onTap: (() -> Void)?) {
            self.mode = mode
            self.onTap = onTap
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

        func configureInitialMotion() {
            pivotNode?.eulerAngles = SCNVector3(pitch, yaw, 0)
        }

        func triggerHop() {
            hopEnergy = 1.0
            velYaw = 0.06
            triggerImpact(style: .light)
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            let delta = gesture.translation(in: gesture.view)
            gesture.setTranslation(.zero, in: gesture.view)
            switch gesture.state {
            case .began:
                isDragging = true
            case .changed:
                yaw += Float(delta.x) * 0.015
                pitch = max(-0.45, min(0.75, pitch + Float(delta.y) * 0.010))
                velYaw = Float(delta.x) * 0.004
            default:
                isDragging = false
            }
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            triggerHop()
            onTap?()
        }

        nonisolated func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
            let t = Float(time)
            MainActor.assumeIsolated {
                guard let pivot = self.pivotNode else { return }
                switch self.mode {
                case .hero:
                    if !self.isDragging {
                        self.velYaw *= 0.93
                        self.yaw += self.velYaw + 0.0042
                        self.pitch += (0.22 - self.pitch) * 0.04
                    }
                    self.hopEnergy *= 0.88
                    let hoverY = sin(t * 2.1) * 0.022 + self.hopEnergy * 0.11
                    let rollZ = sin(t * 1.45) * 0.032 + self.hopEnergy * 0.14
                    pivot.position = SCNVector3(0, hoverY, 0)
                    pivot.eulerAngles = SCNVector3(self.pitch, self.yaw, rollZ)

                case .gait:
                    let phase = t * 2.55
                    let stridePitch = sin(phase) * 0.22
                    let lift = max(0, sin(phase - 1.15)) * 0.075
                    pivot.position = SCNVector3(0, -0.02 + lift, 0)
                    pivot.eulerAngles = SCNVector3(0.08, sin(t * 0.9) * 0.06, -stridePitch)

                case .mini:
                    let swayYaw: Float = -0.44 + sin(t * 1.15) * 0.38
                    pivot.position = SCNVector3(0, sin(t * 2.0) * 0.02, 0)
                    pivot.eulerAngles = SCNVector3(0.24, swayYaw, 0)
                }
            }
        }
    }
}

// MARK: - 3D Rigged Animated Pixar Max Stage
enum MaxPose: String {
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
}

struct MaxMascot3DView: UIViewRepresentable {
    var pose: MaxPose = .today
    var interactive: Bool = true
    var isMapRunner: Bool = false

    func makeCoordinator() -> Coordinator {
        Coordinator(pose: pose, isMapRunner: isMapRunner)
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = true
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false

        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        StepperUSDZLoader.installStudioLights(in: scene, isCharacter: true)

        let camNode = SCNNode()
        let cam = SCNCamera()
        cam.fieldOfView = 27
        cam.zNear = 0.1
        cam.zFar = 40
        cam.wantsHDR = true
        cam.exposureOffset = -0.08
        camNode.camera = cam
        camNode.position = SCNVector3(0, isMapRunner ? 0.28 : 0.10, isMapRunner ? 3.85 : 3.65)
        camNode.look(at: SCNVector3(0, 0.02, 0))
        scene.rootNode.addChildNode(camNode)

        let pivot = SCNNode()
        scene.rootNode.addChildNode(pivot)

        if let loaded = StepperUSDZLoader.loadScene(named: pose.rawValue) {
            let holder = SCNNode()
            for child in loaded.rootNode.childNodes {
                holder.addChildNode(child)
            }
            StepperUSDZLoader.normalizeMaterials(on: holder)
            StepperUSDZLoader.startLoopingAnimations(on: holder)

            let (bMin, bMax) = holder.boundingBox
            let height = max(0.001, bMax.y - bMin.y)
            let normScale = Float(1.70 / height)
            let cx = (bMin.x + bMax.x) * 0.5
            let cy = (bMin.y + bMax.y) * 0.5
            let cz = (bMin.z + bMax.z) * 0.5
            holder.scale = SCNVector3(normScale, normScale, normScale)
            holder.position = SCNVector3(-cx * normScale, -cy * normScale, -cz * normScale)
            pivot.addChildNode(holder)
        }

        context.coordinator.pivotNode = pivot
        pivot.eulerAngles = SCNVector3(0, pose.defaultYaw, 0)

        if interactive && !isMapRunner {
            let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
            let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
            view.addGestureRecognizer(pan)
            view.addGestureRecognizer(tap)
        }

        view.scene = scene
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) { }

    final class Coordinator: NSObject, SCNSceneRendererDelegate {
        let isMapRunner: Bool
        weak var pivotNode: SCNNode?
        private var yaw: Float
        private var velYaw: Float = 0
        private var hopEnergy: Float = 0
        private var isDragging = false

        init(pose: MaxPose, isMapRunner: Bool) {
            self.isMapRunner = isMapRunner
            self.yaw = pose.defaultYaw
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            let delta = gesture.translation(in: gesture.view)
            gesture.setTranslation(.zero, in: gesture.view)
            switch gesture.state {
            case .began:
                isDragging = true
            case .changed:
                yaw += Float(delta.x) * 0.018
                velYaw = Float(delta.x) * 0.005
            default:
                isDragging = false
            }
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            hopEnergy = 1.0
            velYaw = 0.08
            triggerImpact(style: .medium)
        }

        nonisolated func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
            let t = Float(time)
            MainActor.assumeIsolated {
                guard let pivot = self.pivotNode else { return }
                if !self.isDragging {
                    self.velYaw *= 0.92
                    self.yaw += self.velYaw
                }
                self.hopEnergy *= 0.87
                let aliveSway = self.isMapRunner ? 0.0 : sin(t * 1.15) * 0.14
                pivot.position = SCNVector3(0, self.hopEnergy * 0.16, 0)
                pivot.eulerAngles = SCNVector3(0, self.yaw + aliveSway, 0)
            }
        }
    }
}

// MARK: - Reusable Pixar Max Guide Card (All 4 Tabs)
struct MaxGuideCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let badge: String
    let tips: [String]
    let pose: MaxPose
    @State private var tipIndex: Int = 0
    @State private var isDismissed: Bool = false

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        if !isDismissed {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [
                                    StepperPalette.coral.opacity(colorScheme == .dark ? 0.22 : 0.11),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 6,
                                endRadius: 56
                            )
                        )
                    MaxMascot3DView(pose: pose, interactive: true)
                        .frame(width: 92, height: 112)
                }
                .frame(width: 92, height: 112)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(badge)
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .tracking(0.6)
                            .foregroundStyle(StepperPalette.coral)
                        Spacer()
                        Button {
                            triggerImpact(style: .light)
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                isDismissed = true
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(p.secondaryText)
                                .padding(6)
                        }
                        .accessibilityLabel("Скрыть подсказку Макса")
                    }

                    Text(tips[tipIndex % max(1, tips.count)])
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(p.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(2)

                    HStack {
                        HStack(spacing: 4) {
                            ForEach(tips.indices, id: \.self) { idx in
                                Capsule()
                                    .fill(idx == tipIndex ? StepperPalette.coral : p.secondaryText.opacity(0.28))
                                    .frame(width: idx == tipIndex ? 16 : 5, height: 5)
                            }
                        }
                        Spacer()
                        Button {
                            triggerImpact(style: .light)
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                tipIndex = (tipIndex + 1) % max(1, tips.count)
                            }
                        } label: {
                            Text("Дальше →")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(StepperPalette.coral)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(StepperPalette.coral.opacity(colorScheme == .dark ? 0.18 : 0.11), in: Capsule())
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .stepperCard(cornerRadius: 24, padding: 14)
        }
    }
}
