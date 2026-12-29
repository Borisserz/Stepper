//
//  WorkoutRecorderAndFilterTests.swift
//  StepperTests
//
//  Verifies ACSM MET calorie math across all 4 ActivityTypes and custom body
//  weights, GPSLocationFilter guards (accuracy > 30m, stale > 10s, teleport
//  speed caps, batch ingest), pause/resume segment splitting, and Watch-priority
//  dedup policy.
//

import CoreLocation
import CoreMotion
import Foundation
import HealthKit
@testable import Stepper
import SwiftData
import Testing

@Suite("WorkoutRecorder & GPSLocationFilter")
@MainActor
struct WorkoutRecorderAndFilterTests {
    private nonisolated final class StubHealthStore: HealthStoreProviding, @unchecked Sendable {
        var bodyMassKg: Double?
        var saveCallCount = 0

        func isHealthDataAvailable() -> Bool { true }
        func requestAuthorization(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async throws {}
        func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus { .sharingAuthorized }
        func statisticsSum(type: HKQuantityType, unit: HKUnit, start: Date, end: Date) async -> Double? { nil }
        func dailyStatisticsCollection(type: HKQuantityType, unit: HKUnit, days: Int) async -> [Date: Double] { [:] }
        func hourlyStatisticsCollection(type: HKQuantityType, unit: HKUnit, date: Date) async -> [Double] {
            Array(repeating: 0, count: 24)
        }
        func mostRecentQuantity(type: HKQuantityType, unit: HKUnit, lookbackDays: Int?) async -> Double? {
            if type.identifier == HKQuantityTypeIdentifier.bodyMass.rawValue {
                return bodyMassKg
            }
            return nil
        }
        func lifetimeDistanceMeters() async -> Double { 0 }
        func hasOverlappingExternalWorkout(start: Date, end: Date, overlapThreshold: Double) async -> Bool { false }
        func saveWorkout(_ request: WorkoutSaveRequest) async -> HealthKitWriteOutcome {
            saveCallCount += 1
            return HealthKitWriteOutcome(
                workoutUUID: UUID().uuidString,
                energySampleUUID: nil,
                distanceSampleUUID: nil,
                skippedReason: nil,
                errorMessage: nil
            )
        }
        func deleteWorkoutAndSamples(
            workoutUUID: String?,
            energySampleUUID: String?,
            distanceSampleUUID: String?,
            activity: ActivityType
        ) async {}
        func executeObserver(
            type: HKQuantityType,
            handler: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void
        ) -> HKObserverQuery {
            HKObserverQuery(sampleType: type, predicate: nil) { _, done, _ in done() }
        }
        func stopQuery(_ query: HKQuery) {}
        func enableBackgroundDelivery(type: HKObjectType, frequency: HKUpdateFrequency) async throws {}
    }

    private nonisolated final class StubPedometer: PedometerProviding, @unchecked Sendable {
        var isStepCountingAvailable: Bool { false }
        var isCadenceAvailable: Bool { false }
        var isFloorCountingAvailable: Bool { false }
        var authorizationStatus: CMAuthorizationStatus { .notDetermined }
        func startUpdates(from start: Date) -> AsyncStream<PedometerSample> {
            AsyncStream { $0.finish() }
        }
        func stopUpdates() {}
    }

    private nonisolated final class StubCloudSync: WorkoutCloudSyncing, @unchecked Sendable {
        func push(_ dto: WorkoutSessionDTO) async {}
        func fetchAll() async -> [WorkoutSessionDTO] { [] }
        func delete(sessionID: UUID) async {}
        func deleteAllForCurrentUser() async {}
    }

    private func makeInMemoryContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: StepperSchemaV2.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    private func makeRecorder(
        weightKg: Double = 75.0,
        hkBodyMassKg: Double? = nil,
        watchBridge: PhoneWatchBridge? = nil
    ) async -> (WorkoutRecorder, UserDefaults, String, StubHealthStore) {
        let suite = "com.borisdev.StepperTests.recorder.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        let profile = UserProfileStore(defaults: defaults)
        profile.weightKg = weightKg

        let store = StubHealthStore()
        store.bodyMassKg = hkBodyMassKg
        let health = HealthKitManager(storeProvider: store, userProfile: profile)
        if hkBodyMassKg != nil {
            await health.refreshAll()
        }

        let eco = EcosystemSyncManager(
            ecosystemDefaults: defaults,
            stepperDefaults: defaults,
            standardDefaults: defaults
        )
        let recorder = WorkoutRecorder(
            locationManager: LocationManager(),
            healthManager: health,
            pedometer: PedometerService(provider: StubPedometer()),
            ecosystemSync: eco,
            cloudSync: StubCloudSync(),
            userProfile: profile,
            watchBridge: watchBridge
        )
        return (recorder, defaults, suite, store)
    }

    private func makeLocation(
        lat: Double,
        lon: Double,
        accuracy: Double = 5.0,
        speed: Double = 2.0,
        timestamp: Date
    ) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
            altitude: 100,
            horizontalAccuracy: accuracy,
            verticalAccuracy: 5,
            course: 0,
            speed: speed,
            timestamp: timestamp
        )
    }

    @Test("ACSM MET calorie math matches formula across all 4 ActivityTypes and custom body weights")
    func acsmMetCalorieMath() async throws {
        let context = try makeInMemoryContext()
        let testWeights: [Double] = [55.0, 75.0, 92.5]
        let durationSeconds = 1800.0 // 30 minutes

        for weight in testWeights {
            for activity in ActivityType.allCases {
                let (recorder, defaults, suite, _) = await makeRecorder(weightKg: weight)
                defer { defaults.removePersistentDomain(forName: suite) }

                let started = Date().addingTimeInterval(-durationSeconds)
                let session = WorkoutSession(
                    activityRaw: activity.rawValue,
                    startedAt: started,
                    endedAt: Date(),
                    distanceMeters: 2_500,
                    elapsedSeconds: durationSeconds,
                    caloriesKcal: 0,
                    avgPaceSecPerKm: nil,
                    title: "MET Check",
                    isInProgress: true
                )
                context.insert(session)
                recorder.resumeInterruptedSession(session, in: context)

                let expectedKcal = (activity.met * 3.5 * weight) / (200.0 * 60.0) * durationSeconds
                #expect(abs(recorder.effectiveBodyWeightKg - weight) < 0.001)
                #expect(abs(recorder.caloriesKcal - expectedKcal) < 0.01)
                recorder.discard(in: context)
            }
        }

        // HealthKit body mass overrides UserProfile weight when available.
        let (hkRecorder, defaults, suite, _) = await makeRecorder(weightKg: 70.0, hkBodyMassKg: 84.0)
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(abs(hkRecorder.effectiveBodyWeightKg - 84.0) < 0.001)
    }

    @Test("GPSLocationFilter rejects coarse accuracy, stale samples, and teleport spikes across activity limits")
    func gpsLocationFilterGuards() {
        let filter = GPSLocationFilter()
        let now = Date()

        // Accuracy > 30m and negative accuracy rejected.
        let anchor = makeLocation(lat: 53.9000, lon: 27.5600, accuracy: 8.0, timestamp: now.addingTimeInterval(-5))
        let coarse = makeLocation(lat: 53.9002, lon: 27.5600, accuracy: 35.0, timestamp: now.addingTimeInterval(-2))
        let invalidAcc = makeLocation(lat: 53.9002, lon: 27.5600, accuracy: -1.0, timestamp: now.addingTimeInterval(-1))
        let stale = makeLocation(lat: 53.9002, lon: 27.5600, accuracy: 5.0, timestamp: now.addingTimeInterval(-15))
        let jitter = makeLocation(lat: 53.900001, lon: 27.560001, accuracy: 5.0, timestamp: now.addingTimeInterval(-1))

        let rejected = filter.filter(
            batch: [coarse, invalidAcc, stale, jitter],
            lastAccepted: anchor,
            activity: .walk,
            now: now
        )
        #expect(rejected.isEmpty)

        // Teleport guard: ~22 m/s over 2s (~44m = ~0.0004 deg lat) -> rejected for walk (>15 m/s), accepted for ride (<=30 m/s).
        let fastPoint = makeLocation(
            lat: 53.90040,
            lon: 27.5600,
            accuracy: 6.0,
            timestamp: anchor.timestamp.addingTimeInterval(2.0)
        )
        let walkFast = filter.filter(batch: [fastPoint], lastAccepted: anchor, activity: .walk, now: now)
        let rideFast = filter.filter(batch: [fastPoint], lastAccepted: anchor, activity: .ride, now: now)
        #expect(walkFast.isEmpty)
        #expect(rideFast.count == 1)

        // Extreme teleport > 30 m/s (~220m in 2s = ~110 m/s) rejected even for ride.
        let extremeTeleport = makeLocation(
            lat: 53.9020,
            lon: 27.5600,
            accuracy: 6.0,
            timestamp: anchor.timestamp.addingTimeInterval(2.0)
        )
        #expect(filter.filter(batch: [extremeTeleport], lastAccepted: anchor, activity: .ride, now: now).isEmpty)

        // Batch ingest keeps valid points around an injected mid-batch spike.
        let p1 = makeLocation(lat: 53.90000, lon: 27.5600, timestamp: now.addingTimeInterval(-6))
        let p2 = makeLocation(lat: 53.90005, lon: 27.5600, timestamp: now.addingTimeInterval(-4))
        let spike = makeLocation(lat: 53.91000, lon: 27.5600, timestamp: now.addingTimeInterval(-3))
        let p3 = makeLocation(lat: 53.90010, lon: 27.5600, timestamp: now.addingTimeInterval(-2))

        let filteredBatch = filter.filter(batch: [p1, p2, spike, p3], lastAccepted: nil, activity: .run, now: now)
        #expect(filteredBatch.count == 3)
        #expect(filteredBatch.map(\.coordinate.latitude) == [53.90000, 53.90005, 53.90010])
    }

    @Test("Pause and resume split routeSegments without bridging distance across paused gap")
    func pauseResumeSegmentSplitting() async {
        let (recorder, defaults, suite, _) = await makeRecorder()
        defer { defaults.removePersistentDomain(forName: suite) }

        let now = Date()
        recorder.start(activity: .walk)

        let seg1 = [
            makeLocation(lat: 53.90000, lon: 27.5600, timestamp: now.addingTimeInterval(-6)),
            makeLocation(lat: 53.90005, lon: 27.5600, timestamp: now.addingTimeInterval(-4)),
            makeLocation(lat: 53.90010, lon: 27.5600, timestamp: now.addingTimeInterval(-2))
        ]
        recorder.ingest(batch: seg1, now: now)
        let distanceBeforePause = recorder.distanceMeters
        #expect(recorder.routeSegments.count == 1)
        #expect(recorder.routeSegments[0].count == 3)
        #expect(distanceBeforePause > 8.0)

        recorder.pause()
        #expect(recorder.state == .paused)

        // Locations ingested while paused must be ignored.
        recorder.ingest(
            batch: [makeLocation(lat: 53.9050, lon: 27.5600, timestamp: now.addingTimeInterval(-1))],
            now: now
        )
        #expect(recorder.routeSegments.count == 1)

        recorder.resume()
        #expect(recorder.state == .recording)

        // Resume 2 km away: first resumed point starts a new segment and adds 0 jump distance.
        let resumedNow = now.addingTimeInterval(2)
        let seg2 = [
            makeLocation(lat: 53.92000, lon: 27.5600, timestamp: resumedNow.addingTimeInterval(-2)),
            makeLocation(lat: 53.92005, lon: 27.5600, timestamp: resumedNow.addingTimeInterval(-0.5))
        ]
        recorder.ingest(batch: seg2, now: resumedNow)

        #expect(recorder.routeSegments.count == 2)
        #expect(recorder.routeSegments[0].count == 3)
        #expect(recorder.routeSegments[1].count == 2)

        // Total distance must be seg1 + seg2 (~16.6m), NOT ~2.2km across the pause jump.
        #expect(recorder.distanceMeters < 30.0)
        #expect(recorder.distanceMeters > distanceBeforePause)

        recorder.discard()
    }

    @Test("Watch-priority dedup policy defers phone HealthKit write when Watch session is active or overlapping")
    func watchPriorityDedupPolicy() async throws {
        let bridge = PhoneWatchBridge()
        let start = Date().addingTimeInterval(-600)
        let end = Date()

        #expect(!bridge.shouldDeferPhoneHealthKitWrite(start: start, end: end))

        // Active Watch workout always defers iPhone HealthKit write.
        bridge.applyWatchWorkoutState(isActive: true, workoutID: "watch-1", startedAt: start, now: start)
        #expect(bridge.shouldDeferPhoneHealthKitWrite(start: start, end: end))

        // Completed Watch workout recorded over the same interval still defers (>= 70% overlap).
        bridge.applyWatchWorkoutState(isActive: false, workoutID: "watch-1", startedAt: start, now: end)
        #expect(!bridge.isWatchWorkoutActive)
        #expect(bridge.shouldDeferPhoneHealthKitWrite(start: start, end: end))

        // Non-overlapping phone workout is allowed.
        let laterStart = end.addingTimeInterval(120)
        let laterEnd = laterStart.addingTimeInterval(600)
        #expect(!bridge.shouldDeferPhoneHealthKitWrite(start: laterStart, end: laterEnd))
    }
}
