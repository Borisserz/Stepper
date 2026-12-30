//
//  Stepper3DAssetCache.swift
//  Stepper
//
//  Thread-safe off-main USDZ loader & prototype SCNNode cache.
//  Decodes ModelIO PBR textures on a background executor once per asset and
//  returns cloned node trees so multiple views never share mutable SCNNodes.
//

import Foundation
@preconcurrency import ModelIO
@preconcurrency import SceneKit
import SceneKit.ModelIO
import UIKit

/// Wrapper allowing transfer of a freshly cloned `SCNNode` across actor isolation.
/// Each clone is exclusively owned by the receiving view's scene graph.
nonisolated struct ClonedSCNNodeBox: @unchecked Sendable {
    let node: SCNNode
}

actor Stepper3DAssetCache {
    static let shared = Stepper3DAssetCache()

    private var templates: [String: SCNNode] = [:]
    private var failedNames: Set<String> = []
    private var memoryWarningObserver: NSObjectProtocol?

    init() {
        let token = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { _ in
            Task {
                await Stepper3DAssetCache.shared.clearCache()
            }
        }
        self.memoryWarningObserver = token
    }

    func clearCache() {
        templates.removeAll()
        failedNames.removeAll()
    }

    /// Asynchronously preloads the primary USDZ models off the main actor so
    /// 3D hero and tab companions appear immediately without blank placeholders.
    func prewarmDefaultAssets() async {
        let defaults: [(name: String, span: Float, isCharacter: Bool)] = [
            ("stepper_max_3d", 2.0, true),
            ("stepper_max_walk_run", 2.0, true),
            ("stepper_max_progress_coach", 2.0, true),
            ("stepper_max_profile_thumbsup", 2.0, true),
            ("stepper_sneaker_3d", 1.8, false)
        ]
        for item in defaults {
            _ = await clonedNode(named: item.name, targetSpan: item.span, isCharacter: item.isCharacter)
        }
    }

    /// Loads (or retrieves from cache) a normalized, centered clone of the named USDZ asset.
    /// Returns `nil` if the asset is missing or fails to decode so callers can render a 2D fallback.
    func clonedNode(named name: String, targetSpan: Float, isCharacter: Bool) async -> ClonedSCNNodeBox? {
        let cacheKey = "\(name)_\(Int(targetSpan * 100))_\(isCharacter ? "c" : "p")"

        if let cached = templates[cacheKey] {
            return ClonedSCNNodeBox(node: cached.clone())
        }
        if failedNames.contains(cacheKey) {
            return nil
        }

        let loadedBox: ClonedSCNNodeBox? = await Task.detached(priority: .userInitiated) {
            guard let url = Self.resolveURL(named: name) else { return nil }
            guard let scene = Self.loadScene(from: url) else { return nil }
            guard !scene.rootNode.childNodes.isEmpty else { return nil }

            let holder = SCNNode()
            for child in scene.rootNode.childNodes {
                holder.addChildNode(child)
            }
            Self.normalizeMaterials(on: holder)
            if isCharacter {
                Self.stripAnimations(on: holder)
            }

            let (bMin, bMax) = holder.boundingBox
            let dx = bMax.x - bMin.x
            let dy = bMax.y - bMin.y
            let dz = bMax.z - bMin.z
            let span: Float
            if isCharacter {
                span = max(0.001, dy)
            } else {
                span = max(0.001, max(dx, max(dy, dz)))
            }

            let normScale = targetSpan / span
            let cx = (bMin.x + bMax.x) * 0.5
            let cy = (bMin.y + bMax.y) * 0.5
            let cz = (bMin.z + bMax.z) * 0.5

            holder.scale = SCNVector3(normScale, normScale, normScale)
            holder.position = SCNVector3(-cx * normScale, -cy * normScale, -cz * normScale)
            return ClonedSCNNodeBox(node: holder)
        }.value

        guard let loadedBox else {
            failedNames.insert(cacheKey)
            return nil
        }

        templates[cacheKey] = loadedBox.node
        return ClonedSCNNodeBox(node: loadedBox.node.clone())
    }

    // MARK: - Private USDZ Helpers

    private nonisolated static func resolveURL(named name: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: "usdz", subdirectory: "Resources3D") {
            return url
        }
        return Bundle.main.url(forResource: name, withExtension: "usdz")
    }

    private nonisolated static func loadScene(from url: URL) -> SCNScene? {
        if let scene = try? SCNScene(url: url, options: [.checkConsistency: false]),
           !scene.rootNode.childNodes.isEmpty {
            return scene
        }
        let asset = MDLAsset(url: url)
        asset.loadTextures()
        let scene = SCNScene(mdlAsset: asset)
        return scene.rootNode.childNodes.isEmpty ? nil : scene
    }

    /// Removes baked skeletal `SCNAnimationPlayer` tracks on character rigs.
    /// Procedural pivot motion (breathing bob, yaw sway, tap hop) avoids an
    /// intermittent SceneKit Metal skinning-palette race on iOS 26 simulators/devices.
    private nonisolated static func stripAnimations(on node: SCNNode) {
        node.removeAllAnimations()
        for child in node.childNodes {
            stripAnimations(on: child)
        }
    }

    private nonisolated static func normalizeMaterials(on node: SCNNode) {
        if let geom = node.geometry {
            for mat in geom.materials {
                mat.lightingModel = .physicallyBased
                mat.isDoubleSided = true
                if mat.metalness.contents == nil || (mat.metalness.contents as? NSNumber)?.floatValue ?? 0 > 0.1 {
                    mat.metalness.contents = 0.0
                }
            }
        }
        for child in node.childNodes {
            normalizeMaterials(on: child)
        }
    }
}
