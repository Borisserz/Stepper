//
//  LocationManager.swift
//  Stepper
//
//  Single @MainActor @Observable CoreLocation owner for the entire app.
//  Supports power-aware tracking modes (.idle, .mapPreview, .recording) and
//  live CLHeading compass updates.
//

import CoreLocation
import Foundation
import Observation

@MainActor
@Observable
final class LocationManager: NSObject {
    enum TrackingMode: Equatable {
        /// GPS and compass completely off (0 battery drain).
        case idle
        /// Foreground map preview on Tab 2 (~10m accuracy, compass active, no background GPS).
        case mapPreview
        /// Active GPS workout recording (best accuracy, background updates enabled, no auto-pause).
        case recording
        /// Paused workout (coarser accuracy and no heading updates to preserve battery).
        case paused
    }

    private(set) var location: CLLocation?
    private(set) var lastBatch: [CLLocation] = []
    private(set) var headingDegrees: Double?
    private(set) var authorizationStatus: CLAuthorizationStatus
    private(set) var trackingMode: TrackingMode = .idle

    /// Direct batch callback consumed by `WorkoutRecorder` so every CoreLocation fix is ingested.
    @ObservationIgnored var onLocationBatch: (([CLLocation]) -> Void)?

    @ObservationIgnored private let manager = CLLocationManager()

    var isAuthorized: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    override init() {
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 10
        manager.activityType = .fitness
        manager.headingFilter = 2
    }

    func requestAuth() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            applyTrackingMode(trackingMode)
        default:
            break
        }
    }

    func setMode(_ mode: TrackingMode) {
        guard trackingMode != mode else { return }
        trackingMode = mode
        applyTrackingMode(mode)
    }

    // MARK: - Internals

    private func applyTrackingMode(_ mode: TrackingMode) {
        switch mode {
        case .idle:
            manager.stopUpdatingLocation()
            if CLLocationManager.headingAvailable() {
                manager.stopUpdatingHeading()
            }
            if Self.supportsBackgroundLocationUpdates {
                manager.allowsBackgroundLocationUpdates = false
            }
            manager.showsBackgroundLocationIndicator = false

        case .mapPreview:
            guard isAuthorized else { return }
            manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            manager.distanceFilter = 10
            manager.pausesLocationUpdatesAutomatically = true
            if Self.supportsBackgroundLocationUpdates {
                manager.allowsBackgroundLocationUpdates = false
            }
            manager.showsBackgroundLocationIndicator = false
            manager.startUpdatingLocation()
            if CLLocationManager.headingAvailable() {
                manager.startUpdatingHeading()
            }

        case .recording:
            guard isAuthorized else {
                requestAuth()
                return
            }
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.distanceFilter = 3
            manager.activityType = .fitness
            manager.pausesLocationUpdatesAutomatically = false
            if Self.supportsBackgroundLocationUpdates {
                manager.allowsBackgroundLocationUpdates = true
            }
            manager.showsBackgroundLocationIndicator = true
            manager.startUpdatingLocation()
            if CLLocationManager.headingAvailable() {
                manager.startUpdatingHeading()
            }

        case .paused:
            guard isAuthorized else { return }
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            manager.distanceFilter = 50
            manager.pausesLocationUpdatesAutomatically = true
            if CLLocationManager.headingAvailable() {
                manager.stopUpdatingHeading()
            }
            if Self.supportsBackgroundLocationUpdates {
                manager.allowsBackgroundLocationUpdates = false
            }
            manager.showsBackgroundLocationIndicator = false
        }
    }

    private static var supportsBackgroundLocationUpdates: Bool {
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        return modes.contains("location")
    }

    private func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        authorizationStatus = status
        if isAuthorized {
            applyTrackingMode(trackingMode)
        } else {
            trackingMode = .idle
            manager.stopUpdatingLocation()
            if CLLocationManager.headingAvailable() {
                manager.stopUpdatingHeading()
            }
            if Self.supportsBackgroundLocationUpdates {
                manager.allowsBackgroundLocationUpdates = false
            }
            manager.showsBackgroundLocationIndicator = false
        }
    }

    private func handleLocations(_ locations: [CLLocation]) {
        guard !locations.isEmpty else { return }
        lastBatch = locations
        location = locations.last
        onLocationBatch?(locations)
    }

    private func handleHeadingDegrees(_ degrees: Double) {
        guard degrees >= 0 else { return }
        headingDegrees = degrees
    }
}

extension LocationManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.handleAuthorizationChange(status)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in
            self?.handleLocations(locations)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let degrees = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor [weak self] in
            self?.handleHeadingDegrees(degrees)
        }
    }
}
