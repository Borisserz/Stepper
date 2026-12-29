//
//  WorkoutModels.swift
//  Stepper
//
//  Canonical aliases to `StepperSchemaV2` models plus route-segment helpers
//  and strictly `Sendable` DTOs for cloud sync and background processing.
//

import CoreLocation
import Foundation
import SwiftData

typealias WorkoutSession = StepperSchemaV2.WorkoutSession
typealias WorkoutLocation = StepperSchemaV2.WorkoutLocation
typealias WorkoutLocationPoint = StepperSchemaV2.WorkoutLocation

// MARK: - Sendable DTO

nonisolated struct WorkoutSessionDTO: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let activityRaw: String
    let startedAt: Date
    let endedAt: Date
    let updatedAt: Date
    let distanceMeters: Double
    let elapsedSeconds: Double
    let caloriesKcal: Double
    let elevationGainMeters: Double
    let avgPaceSecPerKm: Double?
    let title: String
    let encodedPolyline: String?
    let segmentBreaks: [Int]
    let healthKitWorkoutUUID: String?
    let healthKitEnergySampleUUID: String?
    let healthKitDistanceSampleUUID: String?
    let healthKitSyncSkippedReason: String?

    init(
        id: UUID,
        activityRaw: String,
        startedAt: Date,
        endedAt: Date,
        updatedAt: Date = Date(),
        distanceMeters: Double,
        elapsedSeconds: Double,
        caloriesKcal: Double,
        elevationGainMeters: Double = 0,
        avgPaceSecPerKm: Double? = nil,
        title: String,
        encodedPolyline: String? = nil,
        segmentBreaks: [Int] = [],
        healthKitWorkoutUUID: String? = nil,
        healthKitEnergySampleUUID: String? = nil,
        healthKitDistanceSampleUUID: String? = nil,
        healthKitSyncSkippedReason: String? = nil
    ) {
        self.id = id
        self.activityRaw = activityRaw
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.updatedAt = updatedAt
        self.distanceMeters = distanceMeters
        self.elapsedSeconds = elapsedSeconds
        self.caloriesKcal = caloriesKcal
        self.elevationGainMeters = elevationGainMeters
        self.avgPaceSecPerKm = avgPaceSecPerKm
        self.title = title
        self.encodedPolyline = encodedPolyline
        self.segmentBreaks = segmentBreaks
        self.healthKitWorkoutUUID = healthKitWorkoutUUID
        self.healthKitEnergySampleUUID = healthKitEnergySampleUUID
        self.healthKitDistanceSampleUUID = healthKitDistanceSampleUUID
        self.healthKitSyncSkippedReason = healthKitSyncSkippedReason
    }
}

// MARK: - WorkoutSession Convenience Extensions

extension WorkoutSession {
    /// Locations sorted chronologically (SwiftData relationships have no guaranteed ordering).
    var sortedLocations: [WorkoutLocation] {
        locations.sorted { $0.timestamp < $1.timestamp }
    }

    /// Decoded pause-break indices splitting coordinates into continuous polyline segments.
    var segmentBreaks: [Int] {
        Self.decodeSegmentBreaks(segmentBreaksJSON)
    }

    /// Continuous coordinate segments split at pause/resume boundaries so maps never draw
    /// straight lines across paused intervals. Falls back to `encodedPolyline` when raw
    /// `WorkoutLocation` points were not hydrated (e.g. cloud-restored sessions).
    var routeSegments: [[CLLocationCoordinate2D]] {
        let coords: [CLLocationCoordinate2D]
        let sorted = sortedLocations
        if !sorted.isEmpty {
            coords = sorted.map(\.coordinate)
        } else if let encodedPolyline, !encodedPolyline.isEmpty {
            coords = PolylineCodec.decode(encodedPolyline)
        } else {
            return []
        }
        return Self.splitCoordinates(coords, breaks: segmentBreaks)
    }

    var activityType: ActivityType {
        ActivityType(rawValue: activityRaw) ?? .walk
    }

    func toDTO() -> WorkoutSessionDTO {
        let polyline: String?
        if let existing = encodedPolyline, !existing.isEmpty {
            polyline = existing
        } else {
            let coords = sortedLocations.map(\.coordinate)
            polyline = coords.isEmpty ? nil : PolylineCodec.encode(coords)
        }

        return WorkoutSessionDTO(
            id: id,
            activityRaw: activityRaw,
            startedAt: startedAt,
            endedAt: endedAt,
            updatedAt: updatedAt,
            distanceMeters: distanceMeters,
            elapsedSeconds: elapsedSeconds,
            caloriesKcal: caloriesKcal,
            elevationGainMeters: elevationGainMeters,
            avgPaceSecPerKm: avgPaceSecPerKm,
            title: title,
            encodedPolyline: polyline,
            segmentBreaks: segmentBreaks,
            healthKitWorkoutUUID: healthKitWorkoutUUID,
            healthKitEnergySampleUUID: healthKitEnergySampleUUID,
            healthKitDistanceSampleUUID: healthKitDistanceSampleUUID,
            healthKitSyncSkippedReason: healthKitSyncSkippedReason
        )
    }

    static func fromDTO(_ dto: WorkoutSessionDTO) -> WorkoutSession {
        WorkoutSession(
            id: dto.id,
            activityRaw: dto.activityRaw,
            startedAt: dto.startedAt,
            endedAt: dto.endedAt,
            updatedAt: dto.updatedAt,
            distanceMeters: dto.distanceMeters,
            elapsedSeconds: dto.elapsedSeconds,
            caloriesKcal: dto.caloriesKcal,
            elevationGainMeters: dto.elevationGainMeters,
            avgPaceSecPerKm: dto.avgPaceSecPerKm,
            title: dto.title,
            encodedPolyline: dto.encodedPolyline,
            segmentBreaksJSON: encodeSegmentBreaks(dto.segmentBreaks),
            isInProgress: false,
            healthKitWorkoutUUID: dto.healthKitWorkoutUUID,
            healthKitEnergySampleUUID: dto.healthKitEnergySampleUUID,
            healthKitDistanceSampleUUID: dto.healthKitDistanceSampleUUID,
            healthKitSyncSkippedReason: dto.healthKitSyncSkippedReason
        )
    }

    nonisolated static func encodeSegmentBreaks(_ breaks: [Int]) -> String? {
        let cleaned = Array(Set(breaks.filter { $0 > 0 })).sorted()
        guard !cleaned.isEmpty,
              let data = try? JSONEncoder().encode(cleaned),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return json
    }

    nonisolated static func decodeSegmentBreaks(_ json: String?) -> [Int] {
        guard let json, let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([Int].self, from: data) else {
            return []
        }
        return Array(Set(decoded.filter { $0 > 0 })).sorted()
    }

    nonisolated static func splitCoordinates(
        _ coordinates: [CLLocationCoordinate2D],
        breaks: [Int]
    ) -> [[CLLocationCoordinate2D]] {
        guard !coordinates.isEmpty else { return [] }
        let validBreaks = Array(Set(breaks.filter { $0 > 0 && $0 < coordinates.count })).sorted()
        guard !validBreaks.isEmpty else { return [coordinates] }

        var segments: [[CLLocationCoordinate2D]] = []
        var startIndex = 0
        for breakIndex in validBreaks {
            if breakIndex > startIndex {
                segments.append(Array(coordinates[startIndex..<breakIndex]))
            }
            startIndex = breakIndex
        }
        if startIndex < coordinates.count {
            segments.append(Array(coordinates[startIndex..<coordinates.count]))
        }
        return segments
    }
}

extension WorkoutLocation {
    /// Converts the persisted lat/lon pair into a `CLLocationCoordinate2D`.
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Reconstructs a `CLLocation` for recovery/resumption.
    var clLocation: CLLocation {
        CLLocation(
            coordinate: coordinate,
            altitude: altitudeMeters,
            horizontalAccuracy: horizontalAccuracy,
            verticalAccuracy: 10,
            course: -1,
            speed: speed,
            timestamp: timestamp
        )
    }
}
