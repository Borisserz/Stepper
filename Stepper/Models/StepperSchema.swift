//
//  StepperSchema.swift
//  Stepper
//
//  Versioned SwiftData schemas (V1 -> V2) and lightweight migration plan.
//  V1 matches the legacy store layout (including the 4 empty stub entities so
//  pre-existing SQLite stores migrate smoothly without version-mismatch crashes).
//  V2 keeps only `WorkoutSession` and `WorkoutLocation` (`WorkoutLocationPoint`)
//  and adds defaulted columns for crash-recovery, polylines, pause segments,
//  and elevation gain.
//

import Foundation
import SwiftData

nonisolated enum StepperSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            AppUser.self,
            StepLog.self,
            AIRoute.self,
            BiomechanicData.self,
            WorkoutSession.self,
            WorkoutLocation.self
        ]
    }

    @Model final class AppUser { init() {} }
    @Model final class StepLog { init() {} }
    @Model final class AIRoute { init() {} }
    @Model final class BiomechanicData { init() {} }

    @Model
    final class WorkoutSession {
        @Attribute(.unique) var id: UUID
        var activityRaw: String
        var startedAt: Date
        var endedAt: Date
        var distanceMeters: Double
        var elapsedSeconds: Double
        var caloriesKcal: Double
        var avgPaceSecPerKm: Double?
        var title: String
        var healthKitWorkoutUUID: String?
        var healthKitEnergySampleUUID: String?
        var healthKitDistanceSampleUUID: String?
        var healthKitSyncSkippedReason: String?

        @Relationship(deleteRule: .cascade, inverse: \WorkoutLocation.session)
        var locations: [WorkoutLocation] = []

        init(
            id: UUID = UUID(),
            activityRaw: String,
            startedAt: Date,
            endedAt: Date,
            distanceMeters: Double,
            elapsedSeconds: Double,
            caloriesKcal: Double,
            avgPaceSecPerKm: Double?,
            title: String,
            healthKitWorkoutUUID: String? = nil,
            healthKitEnergySampleUUID: String? = nil,
            healthKitDistanceSampleUUID: String? = nil,
            healthKitSyncSkippedReason: String? = nil
        ) {
            self.id = id
            self.activityRaw = activityRaw
            self.startedAt = startedAt
            self.endedAt = endedAt
            self.distanceMeters = distanceMeters
            self.elapsedSeconds = elapsedSeconds
            self.caloriesKcal = caloriesKcal
            self.avgPaceSecPerKm = avgPaceSecPerKm
            self.title = title
            self.healthKitWorkoutUUID = healthKitWorkoutUUID
            self.healthKitEnergySampleUUID = healthKitEnergySampleUUID
            self.healthKitDistanceSampleUUID = healthKitDistanceSampleUUID
            self.healthKitSyncSkippedReason = healthKitSyncSkippedReason
        }
    }

    @Model
    final class WorkoutLocation {
        var latitude: Double
        var longitude: Double
        var altitudeMeters: Double
        var horizontalAccuracy: Double
        var speed: Double
        var timestamp: Date
        var session: WorkoutSession?

        init(
            latitude: Double,
            longitude: Double,
            altitudeMeters: Double,
            horizontalAccuracy: Double,
            speed: Double,
            timestamp: Date
        ) {
            self.latitude = latitude
            self.longitude = longitude
            self.altitudeMeters = altitudeMeters
            self.horizontalAccuracy = horizontalAccuracy
            self.speed = speed
            self.timestamp = timestamp
        }
    }
}

nonisolated enum StepperSchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            WorkoutSession.self,
            WorkoutLocation.self
        ]
    }

    @Model
    final class WorkoutSession {
        #Index<WorkoutSession>([\.startedAt])

        @Attribute(.unique) var id: UUID
        var activityRaw: String
        var startedAt: Date
        var endedAt: Date
        var updatedAt: Date = Date()
        var distanceMeters: Double
        var elapsedSeconds: Double
        var caloriesKcal: Double
        var elevationGainMeters: Double = 0
        var avgPaceSecPerKm: Double?
        var title: String
        var encodedPolyline: String?
        var segmentBreaksJSON: String?
        var isInProgress: Bool = false
        var healthKitWorkoutUUID: String?
        var healthKitEnergySampleUUID: String?
        var healthKitDistanceSampleUUID: String?
        var healthKitSyncSkippedReason: String?

        @Relationship(deleteRule: .cascade, inverse: \WorkoutLocation.session)
        var locations: [WorkoutLocation] = []

        init(
            id: UUID = UUID(),
            activityRaw: String,
            startedAt: Date,
            endedAt: Date,
            updatedAt: Date = Date(),
            distanceMeters: Double,
            elapsedSeconds: Double,
            caloriesKcal: Double,
            elevationGainMeters: Double = 0,
            avgPaceSecPerKm: Double?,
            title: String,
            encodedPolyline: String? = nil,
            segmentBreaksJSON: String? = nil,
            isInProgress: Bool = false,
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
            self.segmentBreaksJSON = segmentBreaksJSON
            self.isInProgress = isInProgress
            self.healthKitWorkoutUUID = healthKitWorkoutUUID
            self.healthKitEnergySampleUUID = healthKitEnergySampleUUID
            self.healthKitDistanceSampleUUID = healthKitDistanceSampleUUID
            self.healthKitSyncSkippedReason = healthKitSyncSkippedReason
        }
    }

    @Model
    final class WorkoutLocation {
        var latitude: Double
        var longitude: Double
        var altitudeMeters: Double
        var horizontalAccuracy: Double
        var speed: Double
        var timestamp: Date
        var session: WorkoutSession?

        init(
            latitude: Double,
            longitude: Double,
            altitudeMeters: Double,
            horizontalAccuracy: Double,
            speed: Double,
            timestamp: Date
        ) {
            self.latitude = latitude
            self.longitude = longitude
            self.altitudeMeters = altitudeMeters
            self.horizontalAccuracy = horizontalAccuracy
            self.speed = speed
            self.timestamp = timestamp
        }
    }
}

nonisolated enum StepperMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [StepperSchemaV1.self, StepperSchemaV2.self]
    }

    static var stages: [MigrationStage] {
        [migrateV1toV2]
    }

    static let migrateV1toV2 = MigrationStage.lightweight(
        fromVersion: StepperSchemaV1.self,
        toVersion: StepperSchemaV2.self
    )
}
