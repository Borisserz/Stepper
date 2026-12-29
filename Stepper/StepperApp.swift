//
//  StepperApp.swift
//  Stepper
//
//  Canonical app entry point (100% full-free app, zero paywall, zero singletons).
//  Wires locale, Daylight/OLED Kinetic Coral tint, and iPad sidebar-adaptable tabs.
//

import SwiftData
import SwiftUI

@main
struct StepperApp: App {
    @State private var dependencies: AppDependencies
    @AppStorage("stepper.appearanceMode") private var appearanceRaw: String = StepperAppearanceMode.auto.rawValue

    init() {
        _dependencies = State(initialValue: AppDependencies.live())

        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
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
                .environment(dependencies.recorder)
                .environment(dependencies.ecosystemSync)
                .environment(dependencies.firestoreSync)
                .environment(dependencies.aiCoach)
                .environment(\.locale, dependencies.settings.resolvedLocale)
                .modelContainer(dependencies.modelContainer)
                .task {
                    dependencies.ecosystemSync.refreshEcosystemReadState()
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

private struct MainTabsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @Environment(HealthKitManager.self) private var health
    @Environment(EcosystemSyncManager.self) private var ecosystemSync
    @Environment(FirestoreSyncService.self) private var firestoreSync
    @Environment(WorkoutRecorder.self) private var recorder
    @Environment(PedometerService.self) private var pedometer

    @State private var interruptedSession: WorkoutSession?
    @State private var showRecoveredRecorder: Bool = false

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            TodayDashboardView(onStartWalk: { router.selectedTab = 1 })
                .tabItem { Label("tab.today", systemImage: "house.fill") }
                .tag(0)

            WalkGPSTabView()
                .tabItem { Label("tab.walk", systemImage: "mappin.and.ellipse") }
                .tag(1)

            ProgressAnalyticsView()
                .tabItem { Label("tab.progress", systemImage: "chart.bar.fill") }
                .tag(2)

            ProfileHubView()
                .tabItem { Label("tab.profile", systemImage: "person.crop.circle.fill") }
                .tag(3)
        }
        .stepperSidebarAdaptableTabStyle()
        .task {
            checkForInterruptedWorkout()
            await firestoreSync.pullIfNeeded(into: modelContext)
            await health.refreshAll(context: modelContext)
            await health.setupBackgroundDelivery()
            ecosystemSync.refreshEcosystemReadState()
            pedometer.startLiveUpdates()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                pedometer.startLiveUpdates()
                Task {
                    await health.refreshAll(context: modelContext)
                    ecosystemSync.refreshEcosystemReadState()
                }
            } else if phase == .background && recorder.state == .idle {
                pedometer.stopLiveUpdates()
            }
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
