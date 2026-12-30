//
//  WorkoutRecorder.swift
//  Stepper
//
//  Production GPS workout engine with:
//  - Constructor DI (LocationManager, HealthKitManager, PedometerService, EcosystemSync, CloudSync, UserProfileStore)
//  - Batch GPS filtering via `GPSLocationFilter` (accuracy <= 30m, age <= 10s, teleport guard)
//  - Pause/resume segment breaks so maps never draw straight lines over paused gaps
//  - Filtered positive elevation gain calculation
//  - Periodic SwiftData crash-recovery checkpoints every 20s or 25 points (`isInProgress = true`)
//

import CoreLocation
import Foundation
import Observation
import SwiftData
import SwiftUI

@MainActor
@Observable
final class WorkoutRecorder {
    enum State: Equatable {
        case idle
        case recording
        case paused
    }

    nonisolated static let defaultFallbackWeightKg: Double = 75.0
    nonisolated static let checkpointIntervalSeconds: TimeInterval = 20.0
    nonisolated static let checkpointPointBatchSize: Int = 25

    // MARK: - Public Observable State

    private(set) var state: State = .idle
    private(set) var activity: ActivityType = .walk
    private(set) var startedAt: Date?
    private(set) var distanceMeters: Double = 0
    /// Moving time excluding paused intervals.
    private(set) var elapsedSeconds: Double = 0
    /// Filtered cumulative positive altitude gain in metres.
    private(set) var elevationGainMeters: Double = 0
    /// Most recent instantaneous speed in m/s.
    private(set) var currentSpeedMps: Double = 0
    /// Continuous route polyline segments split across pause/resume boundaries.
    private(set) var routeSegments: [[CLLocationCoordinate2D]] = []
    /// Last surfaced error.
    var lastError: String?

    // MARK: - Injected Dependencies

    @ObservationIgnored private let locationManager: LocationManager
    @ObservationIgnored private let healthManager: HealthKitManager
    @ObservationIgnored private let pedometer: PedometerService
    @ObservationIgnored private let ecosystemSync: any EcosystemSyncing
    @ObservationIgnored private let cloudSync: any WorkoutCloudSyncing
    @ObservationIgnored private let userProfile: UserProfileStore
    @ObservationIgnored private let settings: SettingsStore?
    @ObservationIgnored private let liveActivity: WorkoutLiveActivityController?
    @ObservationIgnored private let reviewPrompt: ReviewPromptManager?
    @ObservationIgnored private let watchBridge: PhoneWatchBridge?
    @ObservationIgnored private let locationFilter: GPSLocationFilter

    // MARK: - Internals

    @ObservationIgnored private var activeSessionID: UUID = UUID()
    @ObservationIgnored private var workoutStartPedometerSteps: Int?
    @ObservationIgnored private var bankedPreMidnightSteps: Int = 0
    @ObservationIgnored private var isObservingPedometerBaseline: Bool = false
    @ObservationIgnored private var locations: [CLLocation] = []
    @ObservationIgnored private var segmentBreaks: [Int] = []
    @ObservationIgnored private var pauseResumeEvents: [WorkoutPauseResumeEvent] = []
    @ObservationIgnored private var pendingSegmentBreak: Bool = false
    @ObservationIgnored private var lastElevationAnchorMeters: Double?
    @ObservationIgnored private var lastTickAt: Date?
    @ObservationIgnored private var lastCheckpointAt: Date = .distantPast
    @ObservationIgnored private var pointsSinceLastCheckpoint: Int = 0
    @ObservationIgnored private var persistedLocationCount: Int = 0
    @ObservationIgnored private var lastEncodedLocationCount: Int = 0
    @ObservationIgnored private var cachedEncodedPolyline: String?
    @ObservationIgnored private var polylineEncodeTask: Task<Void, Never>?
    @ObservationIgnored private var checkpointSession: WorkoutSession?
    @ObservationIgnored private weak var checkpointContext: ModelContext?
    @ObservationIgnored private var clock: Timer?

    private static let syncPolylineEncodeThreshold = 250

    init(
        locationManager: LocationManager,
        healthManager: HealthKitManager,
        pedometer: PedometerService,
        ecosystemSync: any EcosystemSyncing,
        cloudSync: any WorkoutCloudSyncing,
        userProfile: UserProfileStore,
        settings: SettingsStore? = nil,
        liveActivity: WorkoutLiveActivityController? = nil,
        reviewPrompt: ReviewPromptManager? = nil,
        watchBridge: PhoneWatchBridge? = nil,
        locationFilter: GPSLocationFilter = GPSLocationFilter()
    ) {
        self.locationManager = locationManager
        self.healthManager = healthManager
        self.pedometer = pedometer
        self.ecosystemSync = ecosystemSync
        self.cloudSync = cloudSync
        self.userProfile = userProfile
        self.settings = settings
        self.liveActivity = liveActivity
        self.reviewPrompt = reviewPrompt
        self.watchBridge = watchBridge
        self.locationFilter = locationFilter

        self.locationManager.onLocationBatch = { [weak self] batch in
            self?.ingest(batch: batch)
        }
        self.pedometer.onBeforeDayChangeReset = { [weak self] in
            self?.handlePedometerDayChange()
        }
    }

    // MARK: - Derived Metrics

    var paceSecPerKm: Double? {
        guard distanceMeters > 0 else { return nil }
        return elapsedSeconds / (distanceMeters / 1000.0)
    }

    var effectiveBodyWeightKg: Double {
        if let hkKg = healthManager.latestBodyMassKg, hkKg > 20 {
            return hkKg
        }
        if userProfile.weightKg > 20 {
            return userProfile.weightKg
        }
        return Self.defaultFallbackWeightKg
    }

    /// Standard ACSM MET calorie rate: `(MET * 3.5 * weightKg) / (200 * 60)` kcal/sec.
    private var kcalPerSecond: Double {
        (activity.met * 3.5 * effectiveBodyWeightKg) / (200.0 * 60.0)
    }

    var caloriesKcal: Double { kcalPerSecond * elapsedSeconds }

    // MARK: - Lifecycle

    func start(activity: ActivityType, in context: ModelContext? = nil) {
        guard state == .idle else { return }
        self.activeSessionID = UUID()
        self.activity = activity
        self.startedAt = Date()
        self.workoutStartPedometerSteps = pedometer.liveTodaySteps > 0 ? pedometer.liveTodaySteps : nil
        self.bankedPreMidnightSteps = 0
        self.distanceMeters = 0
        self.elapsedSeconds = 0
        self.elevationGainMeters = 0
        self.currentSpeedMps = 0
        self.locations.removeAll()
        self.segmentBreaks.removeAll()
        self.pauseResumeEvents.removeAll()
        self.routeSegments.removeAll()
        self.pendingSegmentBreak = false
        self.lastElevationAnchorMeters = nil
        self.lastTickAt = Date()
        self.lastCheckpointAt = Date()
        self.pointsSinceLastCheckpoint = 0
        self.persistedLocationCount = 0
        self.lastEncodedLocationCount = 0
        self.cachedEncodedPolyline = nil
        self.polylineEncodeTask?.cancel()
        self.polylineEncodeTask = nil
        self.checkpointSession = nil
        self.checkpointContext = context
        if locationManager.authorizationStatus == .denied || locationManager.authorizationStatus == .restricted {
            self.lastError = LocalizedUnits.localized(
                "permission.location.denied.subtitle",
                locale: settings?.resolvedLocale ?? LocalizedUnits.resolvedAppLocale(),
                defaultValue: "Location access is turned off. Enable it in Settings to record your GPS route."
            )
        } else {
            self.lastError = nil
        }
        self.state = .recording

        locationManager.setMode(.recording)
        if !pedometer.isActive {
            pedometer.startLiveUpdates()
        }
        observePedometerBaselineIfNeeded()
        startClock()
        liveActivity?.startWorkout(
            workoutID: activeSessionID,
            activity: activity,
            startedAt: startedAt ?? Date(),
            distanceUnitRaw: (settings?.distanceUnit ?? .kilometres).rawValue,
            initialMetrics: .zero
        )
        if let context {
            writeCheckpoint(in: context)
        }
    }

    func pause() {
        guard state == .recording else { return }
        tick()
        state = .paused
        pauseResumeEvents.append(WorkoutPauseResumeEvent(kind: .pause, date: Date()))
        pendingSegmentBreak = !locations.isEmpty
        locationManager.setMode(.paused)
        stopClock()
        syncLiveActivity(force: true)
        if let context = checkpointContext {
            writeCheckpoint(in: context)
        }
    }

    func resume() {
        guard state == .paused else { return }
        let now = Date()
        lastTickAt = now
        pauseResumeEvents.append(WorkoutPauseResumeEvent(kind: .resume, date: now))
        state = .recording
        locationManager.setMode(.recording)
        startClock()
        syncLiveActivity(force: true)
    }

    /// Restores an interrupted `isInProgress == true` SwiftData session into `.paused`
    /// so the user can review and resume cleanly without losing previously recorded points.
    func resumeInterruptedSession(_ session: WorkoutSession, in context: ModelContext) {
        guard state == .idle else { return }
        let sorted = session.sortedLocations
        let restoredLocations = sorted.map(\.clLocation)

        self.activeSessionID = session.id
        self.activity = session.activityType
        self.startedAt = session.startedAt
        self.distanceMeters = session.distanceMeters
        self.elapsedSeconds = session.elapsedSeconds
        self.elevationGainMeters = session.elevationGainMeters
        self.currentSpeedMps = 0
        self.locations = restoredLocations
        self.segmentBreaks = session.segmentBreaks
        self.pauseResumeEvents.removeAll()
        self.pendingSegmentBreak = !restoredLocations.isEmpty
        self.lastElevationAnchorMeters = restoredLocations.last?.altitude
        self.persistedLocationCount = sorted.count
        self.lastEncodedLocationCount = sorted.count
        self.cachedEncodedPolyline = session.encodedPolyline
        self.polylineEncodeTask?.cancel()
        self.polylineEncodeTask = nil
        self.pointsSinceLastCheckpoint = 0
        self.lastCheckpointAt = Date()
        self.checkpointSession = session
        self.checkpointContext = context
        self.lastError = nil
        self.state = .paused
        self.workoutStartPedometerSteps = pedometer.liveTodaySteps > 0 ? pedometer.liveTodaySteps : nil
        self.bankedPreMidnightSteps = 0

        rebuildRouteSegments()
        locationManager.setMode(.paused)
        observePedometerBaselineIfNeeded()
        liveActivity?.startWorkout(
            workoutID: session.id,
            activity: session.activityType,
            startedAt: session.startedAt,
            distanceUnitRaw: (settings?.distanceUnit ?? .kilometres).rawValue,
            initialMetrics: WorkoutLiveActivityMetrics(
                distanceMeters: session.distanceMeters,
                paceSecondsPerKm: session.avgPaceSecPerKm,
                activeCalories: Int(session.caloriesKcal.rounded()),
                steps: workoutStepsDelta,
                isPaused: true,
                accumulatedSeconds: session.elapsedSeconds
            )
        )
    }

    /// Permanently deletes an interrupted checkpoint session without saving it.
    func discardInterruptedSession(_ session: WorkoutSession, in context: ModelContext) {
        context.delete(session)
        try? context.save()
    }

    @discardableResult
    func stop(savingTo context: ModelContext?) async -> WorkoutSession? {
        guard state != .idle else { return nil }
        if state == .recording {
            tick()
        }
        let endedAt = Date()
        stopClock()
        locationManager.setMode(.idle)

        let started = startedAt ?? endedAt
        let sessionID = activeSessionID
        let finalActivity = activity
        let finalDistance = distanceMeters
        let finalElapsed = elapsedSeconds
        let finalCalories = caloriesKcal
        let finalElevation = elevationGainMeters
        let finalPace = paceSecPerKm
        capturePedometerBaselineIfNeeded()
        let finalSteps = workoutStepsDelta
        let finalLocations = locations
        let finalBreaks = segmentBreaks
        let finalPauseResumeEvents = pauseResumeEvents
        let existingCheckpoint = checkpointSession
        let existingPersistedCount = persistedLocationCount
        let targetContext = context ?? checkpointContext

        resetLiveState()

        var saved: WorkoutSession?
        if let targetContext {
            saved = finalizeLocalSession(
                existing: existingCheckpoint,
                existingPersistedCount: existingPersistedCount,
                sessionID: sessionID,
                activity: finalActivity,
                startedAt: started,
                endedAt: endedAt,
                distanceMeters: finalDistance,
                elapsedSeconds: finalElapsed,
                caloriesKcal: finalCalories,
                elevationGainMeters: finalElevation,
                paceSecPerKm: finalPace,
                locations: finalLocations,
                segmentBreaks: finalBreaks,
                in: targetContext
            )
        }

        await liveActivity?.endWorkout(
            finalMetrics: WorkoutLiveActivityMetrics(
                distanceMeters: finalDistance,
                paceSecondsPerKm: finalPace,
                activeCalories: Int(finalCalories.rounded()),
                steps: finalSteps,
                isPaused: true,
                accumulatedSeconds: finalElapsed
            ),
            immediate: false
        )

        let hkOutcome: HealthKitWriteOutcome
        if watchBridge?.shouldDeferPhoneHealthKitWrite(start: started, end: endedAt) == true {
            hkOutcome = .skipped("watch_workout_priority")
        } else {
            let hkRequest = WorkoutSaveRequest(
                sessionID: sessionID,
                activity: finalActivity,
                startedAt: started,
                endedAt: endedAt,
                distanceMeters: finalDistance,
                elapsedSeconds: finalElapsed,
                caloriesKcal: finalCalories,
                samples: finalLocations.map(WorkoutLocationSample.init(location:)),
                pauseResumeEvents: finalPauseResumeEvents
            )
            hkOutcome = await healthManager.saveWorkout(hkRequest)
        }
        if let errorMessage = hkOutcome.errorMessage {
            lastError = errorMessage
        }

        if let saved, !saved.isDeleted, saved.modelContext != nil {
            saved.healthKitWorkoutUUID = hkOutcome.workoutUUID
            saved.healthKitEnergySampleUUID = hkOutcome.energySampleUUID
            saved.healthKitDistanceSampleUUID = hkOutcome.distanceSampleUUID
            saved.healthKitSyncSkippedReason = hkOutcome.skippedReason
            saved.updatedAt = Date()
            if let targetContext {
                do {
                    try targetContext.save()
                } catch {
                    lastError = error.localizedDescription
                }
                ecosystemSync.recomputeStepperDailyWorkouts(from: started, to: endedAt, in: targetContext)
            }
            await healthManager.refreshAll(context: targetContext)
            let dto = saved.toDTO()
            await cloudSync.push(dto)
            if finalElapsed >= 60 {
                let streak = healthManager.currentStreakDays(goal: userProfile.dailyStepGoal)
                reviewPrompt?.recordCompletedWorkout(streakDays: streak)
            }
        }

        return saved
    }

    /// Discards the active recording and removes any in-progress SwiftData checkpoint.
    func discard(in context: ModelContext? = nil) {
        stopClock()
        locationManager.setMode(.idle)
        if let checkpoint = checkpointSession, let targetContext = context ?? checkpointContext {
            targetContext.delete(checkpoint)
            try? targetContext.save()
        }
        resetLiveState()
        Task { [weak liveActivity] in
            await liveActivity?.endWorkout(immediate: true)
        }
    }

    // MARK: - Batch GPS Ingestion

    func ingest(_ location: CLLocation) {
        ingest(batch: [location])
    }

    func ingest(batch: [CLLocation], now: Date = Date()) {
        guard state == .recording, !batch.isEmpty else { return }

        // After a pause/resume break, do not reject the first resumed fix based on distance
        // from the pre-pause fix; treat it as the anchor of the new segment.
        let continuityAnchor = pendingSegmentBreak ? nil : locations.last
        let accepted = locationFilter.filter(
            batch: batch,
            lastAccepted: continuityAnchor,
            activity: activity,
            now: now
        )
        guard !accepted.isEmpty else { return }

        for (index, loc) in accepted.enumerated() {
            if pendingSegmentBreak && index == 0 {
                if !locations.isEmpty {
                    segmentBreaks.append(locations.count)
                }
                pendingSegmentBreak = false
                lastElevationAnchorMeters = loc.verticalAccuracy > 0 && loc.verticalAccuracy <= 20 ? loc.altitude : nil
            } else if let prev = locations.last {
                distanceMeters += loc.distance(from: prev)
                accumulateElevationGain(from: loc)
            } else {
                lastElevationAnchorMeters = loc.verticalAccuracy > 0 && loc.verticalAccuracy <= 20 ? loc.altitude : nil
            }

            locations.append(loc)
            currentSpeedMps = max(0, loc.speed)
            pointsSinceLastCheckpoint += 1
        }

        rebuildRouteSegments()
        maybeWriteCheckpoint()
        syncLiveActivity(force: false)
    }

    // MARK: - Internals

    private func resetLiveState() {
        state = .idle
        startedAt = nil
        distanceMeters = 0
        elapsedSeconds = 0
        elevationGainMeters = 0
        currentSpeedMps = 0
        locations.removeAll()
        segmentBreaks.removeAll()
        pauseResumeEvents.removeAll()
        routeSegments.removeAll()
        pendingSegmentBreak = false
        lastElevationAnchorMeters = nil
        lastTickAt = nil
        pointsSinceLastCheckpoint = 0
        persistedLocationCount = 0
        lastEncodedLocationCount = 0
        cachedEncodedPolyline = nil
        polylineEncodeTask?.cancel()
        polylineEncodeTask = nil
        workoutStartPedometerSteps = nil
        bankedPreMidnightSteps = 0
        isObservingPedometerBaseline = false
        checkpointSession = nil
        checkpointContext = nil
    }

    private func accumulateElevationGain(from location: CLLocation) {
        guard location.verticalAccuracy > 0, location.verticalAccuracy <= 20 else { return }
        if let anchor = lastElevationAnchorMeters {
            let deltaAlt = location.altitude - anchor
            if deltaAlt >= 1.5 {
                elevationGainMeters += deltaAlt
                lastElevationAnchorMeters = location.altitude
            } else if deltaAlt <= -1.5 {
                lastElevationAnchorMeters = location.altitude
            }
        } else {
            lastElevationAnchorMeters = location.altitude
        }
    }

    private func rebuildRouteSegments() {
        let coords = locations.map(\.coordinate)
        routeSegments = WorkoutSession.splitCoordinates(coords, breaks: segmentBreaks)
    }

    private func startClock() {
        stopClock()
        clock = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
    }

    private func stopClock() {
        clock?.invalidate()
        clock = nil
    }

    var currentWorkoutStepsDelta: Int {
        workoutStepsDelta
    }

    func capturePedometerBaselineIfNeeded() {
        guard workoutStartPedometerSteps == nil else { return }
        let current = pedometer.liveTodaySteps
        if current > 0 {
            workoutStartPedometerSteps = current
            isObservingPedometerBaseline = false
        }
    }

    private func observePedometerBaselineIfNeeded() {
        guard state != .idle, workoutStartPedometerSteps == nil, !isObservingPedometerBaseline else {
            return
        }
        isObservingPedometerBaseline = true
        withObservationTracking { [weak self] in
            _ = self?.pedometer.liveTodaySteps
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isObservingPedometerBaseline = false
                guard self.state != .idle else { return }
                self.capturePedometerBaselineIfNeeded()
                self.observePedometerBaselineIfNeeded()
            }
        }
    }

    func handlePedometerDayChange() {
        guard state != .idle else { return }
        bankedPreMidnightSteps = workoutStepsDelta
        workoutStartPedometerSteps = 0
        isObservingPedometerBaseline = false
    }

    private var workoutStepsDelta: Int {
        guard let baseline = workoutStartPedometerSteps else { return bankedPreMidnightSteps }
        return bankedPreMidnightSteps + max(0, pedometer.liveTodaySteps - baseline)
    }

    private func syncLiveActivity(force: Bool) {
        guard state != .idle else { return }
        capturePedometerBaselineIfNeeded()
        liveActivity?.updateWorkout(
            WorkoutLiveActivityMetrics(
                distanceMeters: distanceMeters,
                paceSecondsPerKm: paceSecPerKm,
                activeCalories: Int(caloriesKcal.rounded()),
                steps: workoutStepsDelta,
                isPaused: state == .paused,
                accumulatedSeconds: elapsedSeconds
            ),
            force: force
        )
    }

    private func tick() {
        guard state == .recording else { return }
        let now = Date()
        if let last = lastTickAt {
            elapsedSeconds += max(0, now.timeIntervalSince(last))
        }
        lastTickAt = now
        capturePedometerBaselineIfNeeded()
        maybeWriteCheckpoint(now: now)
        syncLiveActivity(force: false)
    }

    // MARK: - SwiftData Checkpointing & Finalization

    private func maybeWriteCheckpoint(now: Date = Date()) {
        guard let context = checkpointContext else { return }
        let timeElapsed = now.timeIntervalSince(lastCheckpointAt) >= Self.checkpointIntervalSeconds
        let enoughPoints = pointsSinceLastCheckpoint >= Self.checkpointPointBatchSize
        guard timeElapsed || enoughPoints else { return }
        writeCheckpoint(in: context, now: now)
    }

    private func writeCheckpoint(in context: ModelContext, now: Date = Date()) {
        let started = startedAt ?? now
        let session: WorkoutSession
        if let existing = checkpointSession {
            session = existing
        } else {
            let created = WorkoutSession(
                id: activeSessionID,
                activityRaw: activity.rawValue,
                startedAt: started,
                endedAt: now,
                updatedAt: now,
                distanceMeters: distanceMeters,
                elapsedSeconds: elapsedSeconds,
                caloriesKcal: caloriesKcal,
                elevationGainMeters: elevationGainMeters,
                avgPaceSecPerKm: paceSecPerKm,
                title: defaultTitle(for: activity, at: started),
                encodedPolyline: nil,
                segmentBreaksJSON: WorkoutSession.encodeSegmentBreaks(segmentBreaks),
                isInProgress: true
            )
            context.insert(created)
            checkpointSession = created
            session = created
        }

        session.endedAt = now
        session.updatedAt = now
        session.distanceMeters = distanceMeters
        session.elapsedSeconds = elapsedSeconds
        session.caloriesKcal = caloriesKcal
        session.elevationGainMeters = elevationGainMeters
        session.avgPaceSecPerKm = paceSecPerKm
        updateCheckpointPolyline(for: session)
        session.segmentBreaksJSON = WorkoutSession.encodeSegmentBreaks(segmentBreaks)
        session.isInProgress = true

        appendUnsavedLocations(to: session, in: context)

        do {
            try context.save()
            lastCheckpointAt = now
            pointsSinceLastCheckpoint = 0
        } catch {
            #if DEBUG
            print("[WorkoutRecorder] checkpoint save failed: \(error.localizedDescription)")
            #endif
        }
    }

    private func updateCheckpointPolyline(for session: WorkoutSession) {
        let count = locations.count
        guard count > 0 else {
            cachedEncodedPolyline = nil
            lastEncodedLocationCount = 0
            session.encodedPolyline = nil
            return
        }
        guard count != lastEncodedLocationCount else {
            session.encodedPolyline = cachedEncodedPolyline
            return
        }
        if count < Self.syncPolylineEncodeThreshold {
            let encoded = PolylineCodec.encode(locations.map(\.coordinate))
            cachedEncodedPolyline = encoded
            lastEncodedLocationCount = count
            session.encodedPolyline = encoded
            return
        }
        guard count - lastEncodedLocationCount >= Self.checkpointPointBatchSize else {
            session.encodedPolyline = cachedEncodedPolyline
            return
        }
        let pairs = locations.map { ($0.coordinate.latitude, $0.coordinate.longitude) }
        let targetSessionID = activeSessionID
        polylineEncodeTask?.cancel()
        polylineEncodeTask = Task.detached(priority: .utility) { [weak self] in
            let coords = pairs.map { CLLocationCoordinate2D(latitude: $0.0, longitude: $0.1) }
            let encoded = PolylineCodec.encode(coords)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.activeSessionID == targetSessionID, self.state != .idle else { return }
                self.cachedEncodedPolyline = encoded
                self.lastEncodedLocationCount = count
                if let session = self.checkpointSession, !session.isDeleted {
                    session.encodedPolyline = encoded
                    try? self.checkpointContext?.save()
                }
            }
        }
    }

    private func appendUnsavedLocations(to session: WorkoutSession, in context: ModelContext) {
        guard persistedLocationCount < locations.count else { return }
        for index in persistedLocationCount..<locations.count {
            let loc = locations[index]
            let sample = WorkoutLocation(
                latitude: loc.coordinate.latitude,
                longitude: loc.coordinate.longitude,
                altitudeMeters: loc.altitude,
                horizontalAccuracy: loc.horizontalAccuracy,
                speed: max(0, loc.speed),
                timestamp: loc.timestamp
            )
            sample.session = session
            session.locations.append(sample)
            context.insert(sample)
        }
        persistedLocationCount = locations.count
    }

    // swiftlint:disable:next function_parameter_count
    private func finalizeLocalSession(
        existing: WorkoutSession?,
        existingPersistedCount: Int,
        sessionID: UUID,
        activity: ActivityType,
        startedAt: Date,
        endedAt: Date,
        distanceMeters: Double,
        elapsedSeconds: Double,
        caloriesKcal: Double,
        elevationGainMeters: Double,
        paceSecPerKm: Double?,
        locations: [CLLocation],
        segmentBreaks: [Int],
        in context: ModelContext
    ) -> WorkoutSession {
        let polyline = locations.isEmpty ? nil : PolylineCodec.encode(locations.map(\.coordinate))
        let breaksJSON = WorkoutSession.encodeSegmentBreaks(segmentBreaks)

        let session: WorkoutSession
        if let existing {
            session = existing
            session.endedAt = endedAt
            session.updatedAt = endedAt
            session.distanceMeters = distanceMeters
            session.elapsedSeconds = elapsedSeconds
            session.caloriesKcal = caloriesKcal
            session.elevationGainMeters = elevationGainMeters
            session.avgPaceSecPerKm = paceSecPerKm
            session.encodedPolyline = polyline
            session.segmentBreaksJSON = breaksJSON
            session.isInProgress = false
        } else {
            let created = WorkoutSession(
                id: sessionID,
                activityRaw: activity.rawValue,
                startedAt: startedAt,
                endedAt: endedAt,
                updatedAt: endedAt,
                distanceMeters: distanceMeters,
                elapsedSeconds: elapsedSeconds,
                caloriesKcal: caloriesKcal,
                elevationGainMeters: elevationGainMeters,
                avgPaceSecPerKm: paceSecPerKm,
                title: defaultTitle(for: activity, at: startedAt),
                encodedPolyline: polyline,
                segmentBreaksJSON: breaksJSON,
                isInProgress: false
            )
            context.insert(created)
            session = created
        }

        let startIdx = existing == nil ? 0 : existingPersistedCount
        if startIdx < locations.count {
            for index in startIdx..<locations.count {
                let loc = locations[index]
                let sample = WorkoutLocation(
                    latitude: loc.coordinate.latitude,
                    longitude: loc.coordinate.longitude,
                    altitudeMeters: loc.altitude,
                    horizontalAccuracy: loc.horizontalAccuracy,
                    speed: max(0, loc.speed),
                    timestamp: loc.timestamp
                )
                sample.session = session
                session.locations.append(sample)
                context.insert(sample)
            }
        }

        do {
            try context.save()
        } catch {
            lastError = error.localizedDescription
        }
        return session
    }

    private func defaultTitle(for activity: ActivityType, at start: Date) -> String {
        let locale = settings?.resolvedLocale ?? LocalizedUnits.resolvedAppLocale()
        return LocalizedUnits.workoutDefaultTitle(for: activity, at: start, locale: locale)
    }
}
