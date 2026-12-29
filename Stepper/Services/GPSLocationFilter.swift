//
//  GPSLocationFilter.swift
//  Stepper
//
//  Batch-filters CoreLocation updates before recording to reject low-accuracy fixes,
//  stale cached samples, parked GPS jitter, and unrealistic teleport spikes.
//

import CoreLocation
import Foundation

nonisolated struct GPSLocationFilter: Sendable {
    static let maxHorizontalAccuracyMeters: CLLocationAccuracy = 30.0
    static let maxSampleAgeSeconds: TimeInterval = 10.0
    static let minMovementDeltaMeters: CLLocationDistance = 1.0

    let maxHorizontalAccuracy: CLLocationAccuracy
    let maxSampleAge: TimeInterval
    let minMovementDelta: CLLocationDistance

    init(
        maxHorizontalAccuracy: CLLocationAccuracy = Self.maxHorizontalAccuracyMeters,
        maxSampleAge: TimeInterval = Self.maxSampleAgeSeconds,
        minMovementDelta: CLLocationDistance = Self.minMovementDeltaMeters
    ) {
        self.maxHorizontalAccuracy = maxHorizontalAccuracy
        self.maxSampleAge = maxSampleAge
        self.minMovementDelta = minMovementDelta
    }

    /// Filters a batch of `CLLocation` fixes in chronological order, updating the running
    /// last-accepted fix so consecutive teleport spikes are also rejected.
    func filter(
        batch: [CLLocation],
        lastAccepted: CLLocation?,
        activity: ActivityType,
        now: Date = Date()
    ) -> [CLLocation] {
        guard !batch.isEmpty else { return [] }

        let maxSpeedMps = activity.maxPlausibleSpeedMps
        var accepted: [CLLocation] = []
        accepted.reserveCapacity(batch.count)
        var previous = lastAccepted

        for candidate in batch {
            // 1. Accuracy guard: reject invalid (< 0) or coarse (> 30m) fixes.
            guard candidate.horizontalAccuracy > 0,
                  candidate.horizontalAccuracy <= maxHorizontalAccuracy else {
                continue
            }

            // 2. Freshness guard: reject stale cached fixes older than 10 seconds.
            guard abs(now.timeIntervalSince(candidate.timestamp)) <= maxSampleAge else {
                continue
            }

            // 3. Coordinate validity guard.
            guard CLLocationCoordinate2DIsValid(candidate.coordinate) else {
                continue
            }

            // 4. Continuity & teleport guard relative to the previous accepted fix.
            if let prev = previous {
                let dt = candidate.timestamp.timeIntervalSince(prev.timestamp)
                guard dt > 0 else { continue }

                let delta = candidate.distance(from: prev)
                guard delta >= minMovementDelta else { continue }

                let impliedSpeedMps = delta / dt
                guard impliedSpeedMps <= maxSpeedMps else { continue }
            }

            accepted.append(candidate)
            previous = candidate
        }

        return accepted
    }
}
