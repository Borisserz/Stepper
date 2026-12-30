//
//  StepperApp.swift
//  Stepper
//
//  Canonical app entry point (100% full-free app, zero paywall, zero singletons).
//  Wires locale, Daylight/OLED Kinetic Coral tint, and iPad sidebar-adaptable tabs.
//

import StoreKit
import SwiftData
import SwiftUI

@main
struct StepperApp: App {
    @State private var dependencies: AppDependencies
    @AppStorage("stepper.appearanceMode") private var appearanceRaw: String = StepperAppearanceMode.auto.rawValue

    init() {
        _dependencies = State(initialValue: AppDependencies.live())
    }

    var body: some Scene {
        WindowGroup {
            RootRouterView()
                .environment(dependencies)
                .environment(dependencies.router)
                .environment(dependencies.account)
                .environment(dependencies.settings)
                .environment(dependencies.userProfile)
                .environment(dependencies.health)
                .environment(dependencies.location)
                .environment(dependencies.pedometer)
                .environment(dependencies.liveActivity)
                .environment(dependencies.notifications)
                .environment(dependencies.reviewPrompt)
                .environment(dependencies.recorder)
                .environment(dependencies.ecosystemSync)
                .environment(dependencies.firestoreSync)
                .environment(dependencies.aiCoach)
                .environment(\.locale, dependencies.settings.resolvedLocale)
                .modelContainer(dependencies.modelContainer)
                .task {
                    #if DEBUG
                    if AppRouter.debugLaunchRoute != nil {
                        return
                    }
                    #endif
                    dependencies.ecosystemSync.refreshEcosystemReadState()
                    await dependencies.liveActivity.cleanupOrphanedActivitiesIfNeeded(
                        isRecording: dependencies.recorder.state != .idle
                    )
                    await dependencies.notifications.refreshAuthorizationStatus()
                    if let pending = StepperIntentBridge.consumePendingDeepLink() {
                        dependencies.router.handle(pending)
                    }
                }
                .onOpenURL { url in
                    if let link = StepperDeepLink(url: url) {
                        dependencies.router.handle(link)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: StepperIntentBridge.deepLinkNotification)) { notification in
                    if let pending = StepperIntentBridge.consumePendingDeepLink() {
                        dependencies.router.handle(pending)
                    } else if let url = notification.object as? URL, let link = StepperDeepLink(url: url) {
                        dependencies.router.handle(link)
                    }
                }
                .preferredColorScheme((StepperAppearanceMode(rawValue: appearanceRaw) ?? .auto).preferredColorScheme)
                .tint(StepperPalette.coral)
                #if os(macOS)
                .frame(width: 393, height: 852)
                #endif
        }
        #if os(macOS)
        .windowResizability(.contentSize)
        #endif
    }
}

// MARK: - Root Router

struct RootRouterView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppRouter.self) private var router
    @Environment(AccountManager.self) private var account
    @Environment(WorkoutRecorder.self) private var recorder
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        ZStack {
            switch router.flowState {
            case .auth:
                OnboardingAuthView {
                    if reduceMotion {
                        router.completeAuth()
                    } else {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                            router.completeAuth()
                        }
                    }
                }
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))

            case .metrics:
                OnboardingMetricsView {
                    if reduceMotion {
                        router.completeMetrics()
                    } else {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                            router.completeMetrics()
                        }
                    }
                }
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))

            case .main:
                MainTabsView()
                    .transition(.opacity)
            }
        }
        .onChange(of: account.isSignedIn) { _, signedIn in
            if !signedIn && router.flowState != .auth {
                if recorder.state != .idle {
                    recorder.discard(in: modelContext)
                }
                LocalDataPurger.purgeWorkouts(in: modelContext)
                if reduceMotion {
                    router.handleSignOut()
                } else {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                        router.handleSignOut()
                    }
                }
            }
        }
    }
}

/// Owns the "wipe local SwiftData" responsibility so it's testable and not duplicated.
enum LocalDataPurger {
    static func purgeWorkouts(in context: ModelContext) {
        do {
            try context.delete(model: WorkoutLocation.self)
            try context.delete(model: WorkoutSession.self)
            try context.save()
        } catch {
            #if DEBUG
            print("[LocalDataPurger] purge failed: \(error)")
            #endif
        }
    }
}

// MARK: - Main Tabs

private struct WorkoutLaunchRequest: Identifiable {
    let id = UUID()
    let activity: ActivityType
    let autoStart: Bool
}

private struct MainTabsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppDependencies.self) private var dependencies
    @Environment(AppRouter.self) private var router
    @Environment(AccountManager.self) private var account
    @Environment(SettingsStore.self) private var settings
    @Environment(UserProfileStore.self) private var userProfile
    @Environment(HealthKitManager.self) private var health
    @Environment(EcosystemSyncManager.self) private var ecosystemSync
    @Environment(FirestoreSyncService.self) private var firestoreSync
    @Environment(WorkoutRecorder.self) private var recorder
    @Environment(PedometerService.self) private var pedometer
    @Environment(StepperNotificationManager.self) private var notifications
    @Environment(ReviewPromptManager.self) private var reviewPrompt

    @State private var interruptedSession: WorkoutSession?
    @State private var showRecoveredRecorder: Bool = false
    @State private var deepLinkWorkoutLaunch: WorkoutLaunchRequest?
    #if DEBUG
    @State private var debugSheet: DebugLaunchRoute?
    @State private var debugShowRecord: Bool = false
    @State private var debugDidPresentRoute: Bool = false
    #endif

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            Tab("tab.today", systemImage: "house.fill", value: 0) {
                TodayDashboardView(onStartWalk: { router.selectedTab = 1 })
            }

            Tab("tab.walk", systemImage: "mappin.and.ellipse", value: 1) {
                WalkGPSTabView()
            }

            Tab("tab.progress", systemImage: "chart.bar.fill", value: 2) {
                ProgressAnalyticsView()
            }

            Tab("tab.profile", systemImage: "person.crop.circle.fill", value: 3) {
                ProfileHubView()
            }
        }
        .stepperSidebarAdaptableTabStyle()
        .safeAreaInset(edge: .top, spacing: 0) {
            if case .inMemoryFallback(let reason) = dependencies.storageStatus {
                StorageFallbackBanner(reason: reason)
            }
        }
        .task {
            #if DEBUG
            if let route = AppRouter.debugLaunchRoute {
                await health.refreshAll(context: modelContext)
                if AppRouter.debugSeedDataEnabled {
                    pedometer.startLiveUpdates()
                }
                presentDebugRouteIfNeeded(route)
                return
            }
            #endif
            checkForInterruptedWorkout()
            consumeRouterWorkoutActions()
            await firestoreSync.pullIfNeeded(into: modelContext, ecosystemSync: ecosystemSync)
            await health.refreshAll(context: modelContext)
            await health.setupBackgroundDelivery()
            ecosystemSync.startObservingEcosystemNotifications()
            ecosystemSync.refreshEcosystemReadState()
            pedometer.startLiveUpdates()
            await syncRemindersAndReviewMilestone()
        }
        .onChange(of: pedometer.liveTodaySteps) { _, newSteps in
            #if DEBUG
            if AppRouter.debugLaunchRoute != nil { return }
            #endif
            guard newSteps > 0 else { return }
            flushEcosystemSnapshot(force: false)
        }
        .onChange(of: userProfile.dailyStepGoal) { _, _ in
            #if DEBUG
            if AppRouter.debugLaunchRoute != nil { return }
            #endif
            flushEcosystemSnapshot(force: false)
        }
        .onChange(of: router.stepsRefreshTrigger) { _, _ in
            #if DEBUG
            if AppRouter.debugLaunchRoute != nil { return }
            #endif
            Task {
                if health.isAvailable {
                    await health.refreshAll(context: modelContext)
                } else {
                    flushEcosystemSnapshot(force: true)
                    ecosystemSync.refreshEcosystemReadState()
                }
            }
        }
        .onChange(of: account.account?.method) { _, newMethod in
            guard newMethod == .apple else { return }
            Task {
                await firestoreSync.reconcile(in: modelContext, ecosystemSync: ecosystemSync)
            }
        }
        .onChange(of: account.account?.userID) { _, _ in
            guard account.account?.method == .apple else { return }
            Task {
                await firestoreSync.reconcile(in: modelContext, ecosystemSync: ecosystemSync)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            #if DEBUG
            if AppRouter.debugLaunchRoute != nil { return }
            #endif
            if phase == .active {
                ecosystemSync.startObservingEcosystemNotifications()
                pedometer.startLiveUpdates()
                if let pending = StepperIntentBridge.consumePendingDeepLink() {
                    router.handle(pending)
                }
                consumeRouterWorkoutActions()
                Task {
                    if account.account?.method == .apple {
                        await firestoreSync.reconcile(in: modelContext, ecosystemSync: ecosystemSync)
                    }
                    if health.isAvailable {
                        await health.refreshAll(context: modelContext)
                    } else {
                        flushEcosystemSnapshot(force: true)
                        ecosystemSync.refreshEcosystemReadState()
                    }
                    await syncRemindersAndReviewMilestone()
                }
            } else if phase == .inactive {
                if health.hasCompletedInitialRefresh || pedometer.liveTodaySteps > 0 {
                    flushEcosystemSnapshot(force: true)
                }
            } else if phase == .background {
                if health.hasCompletedInitialRefresh || pedometer.liveTodaySteps > 0 {
                    flushEcosystemSnapshot(force: true)
                }
                if recorder.state == .idle {
                    pedometer.stopLiveUpdates()
                }
            }
        }
        .onChange(of: router.pendingWorkoutLaunch) { _, _ in
            consumeRouterWorkoutActions()
        }
        .onChange(of: router.shouldPresentActiveWorkout) { _, _ in
            consumeRouterWorkoutActions()
        }
        .onChange(of: reviewPrompt.pendingReviewRequestID) { _, newValue in
            guard newValue != nil else { return }
            requestReview()
            reviewPrompt.markReviewPromptConsumed()
        }
        .sheet(item: $interruptedSession) { session in
            WorkoutRecoverySheet(
                session: session,
                onResume: {
                    recorder.resumeInterruptedSession(session, in: modelContext)
                    interruptedSession = nil
                    showRecoveredRecorder = true
                },
                onDiscard: {
                    recorder.discardInterruptedSession(session, in: modelContext)
                    interruptedSession = nil
                }
            )
            .interactiveDismissDisabled()
        }
        .fullScreenCover(isPresented: $showRecoveredRecorder) {
            RecordWorkoutView(initialActivity: recorder.activity)
        }
        .fullScreenCover(item: $deepLinkWorkoutLaunch) { launch in
            RecordWorkoutView(initialActivity: launch.activity, autoStart: launch.autoStart)
        }
        #if DEBUG
        .fullScreenCover(isPresented: $debugShowRecord) {
            RecordWorkoutView(initialActivity: .walk, autoStart: false)
        }
        .sheet(item: $debugSheet) { route in
            debugSheetView(for: route)
        }
        #endif
    }

    #if DEBUG
    private func presentDebugRouteIfNeeded(_ route: DebugLaunchRoute) {
        guard !debugDidPresentRoute else { return }
        debugDidPresentRoute = true
        switch route {
        case .record:
            debugShowRecord = true
        case .recovery:
            interruptedSession = WorkoutSession(
                activityRaw: ActivityType.walk.rawValue,
                startedAt: Date().addingTimeInterval(-1_420),
                endedAt: Date(),
                distanceMeters: 2_180,
                elapsedSeconds: 1_420,
                caloriesKcal: 132,
                avgPaceSecPerKm: 651,
                title: "Evening Walk",
                isInProgress: true
            )
        case .history, .personalHub, .coach, .calendar, .dayDetail, .expeditions, .widgets, .bodyMetrics, .legalPrivacy, .watchPreview:
            debugSheet = route
        default:
            break
        }
    }

    @ViewBuilder
    private func debugSheetView(for route: DebugLaunchRoute) -> some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        switch route {
        case .history:
            WorkoutHistoryView()
        case .personalHub:
            PersonalHubView()
        case .coach:
            NavigationStack {
                AICoachChatView()
                    .background(p.canvas.ignoresSafeArea())
                    .navigationTitle(Text("today.aiCoach.navTitle"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("common.done") { debugSheet = nil }
                                .fontWeight(.semibold)
                                .foregroundStyle(StepperPalette.coral)
                        }
                    }
            }
        case .calendar:
            StreakCalendarCurlSheet()
        case .dayDetail:
            DayHourlyBreakdownSheet(date: Date())
        case .expeditions:
            ExpeditionsIslandsSheet()
        case .widgets:
            WidgetsSetupGuideSheet()
        case .bodyMetrics:
            BodyMetricsEditorSheet()
        case .legalPrivacy:
            LegalSheet(kind: .privacy)
        case .watchPreview:
            WatchShowcasePreviewView(initialScreen: AppRouter.debugWatchScreen)
        default:
            EmptyView()
        }
    }
    #endif

    private func consumeRouterWorkoutActions() {
        if let requestedActivity = router.pendingWorkoutLaunch {
            router.pendingWorkoutLaunch = nil
            deepLinkWorkoutLaunch = WorkoutLaunchRequest(
                activity: requestedActivity,
                autoStart: recorder.state == .idle
            )
        } else if router.shouldPresentActiveWorkout {
            router.shouldPresentActiveWorkout = false
            deepLinkWorkoutLaunch = WorkoutLaunchRequest(
                activity: recorder.activity,
                autoStart: false
            )
        }
    }

    private func flushEcosystemSnapshot(force: Bool) {
        let steps = max(Int((health.todaySteps ?? 0).rounded()), pedometer.liveTodaySteps)
        let goal = max(1_000, Int(userProfile.dailyStepGoal.rounded()))
        let streak = health.currentStreakDays(goal: userProfile.dailyStepGoal)
        ecosystemSync.publishLiveStepsIfNeeded(
            for: Date(),
            steps: steps,
            stepGoal: goal,
            distanceMeters: health.todayDistanceMeters ?? 0,
            activeCaloriesBurned: Int((health.todayActiveKilocalories ?? 0).rounded()),
            streakDays: streak,
            recentDailySteps: health.recentDailySteps,
            context: modelContext,
            force: force
        )
    }

    private func syncRemindersAndReviewMilestone() async {
        let steps = max(Int((health.todaySteps ?? 0).rounded()), pedometer.liveTodaySteps)
        let goal = max(1_000, Int(userProfile.dailyStepGoal.rounded()))
        let streak = health.currentStreakDays(goal: userProfile.dailyStepGoal)
        reviewPrompt.evaluateStreakMilestone(streak)
        await notifications.rescheduleReminders(
            isEnabled: settings.notificationsEnabled,
            currentSteps: steps,
            stepGoal: goal,
            streakDays: streak
        )
    }

    private func checkForInterruptedWorkout() {
        guard recorder.state == .idle else { return }
        var descriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate<WorkoutSession> { $0.isInProgress },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        if let found = try? modelContext.fetch(descriptor).first {
            interruptedSession = found
        }
    }
}

private struct StorageFallbackBanner: View {
    @Environment(\.colorScheme) private var colorScheme
    let reason: String

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(StepperPalette.coralFill, in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("storage.fallback.title")
                    .font(.footnote.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                Text("storage.fallback.message")
                    .font(.caption)
                    .foregroundStyle(p.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(p.cardSurface)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(StepperPalette.coralFill.opacity(0.45))
                .frame(height: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("storage.fallback.title"))
        .accessibilityValue(Text("storage.fallback.message"))
        .accessibilityHint(Text(reason))
    }
}

private extension View {
    @ViewBuilder
    func stepperSidebarAdaptableTabStyle() -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *) {
            self.tabViewStyle(.sidebarAdaptable)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
