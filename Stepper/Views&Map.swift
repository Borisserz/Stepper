//
//  Views&Map.swift
//  Stepper
//
//  Legacy GPS simulation view stripped of legacy singletons and mock state
//  so Wave 1 builds cleanly until legacy files are removed in Wave B1.
//

import MapKit
import SwiftUI

struct GPSTabView: View {
    @Environment(HealthKitManager.self) private var health
    @Environment(LocationManager.self) private var locManager
    @State private var showRecordSheet = false

    var body: some View {
        ZStack {
            AppTheme.bgDark.ignoresSafeArea()
            VStack(spacing: 16) {
                Text("Stepper GPS")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                Text("Сегодня: \(Int((health.todaySteps ?? 0).rounded())) шагов")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Начать запись") {
                    StepperHaptics.impact(.medium)
                    showRecordSheet = true
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .onAppear { locManager.requestAuth() }
        .fullScreenCover(isPresented: $showRecordSheet) {
            RecordWorkoutView()
        }
    }
}
