//
//  StepperControls.swift
//  StepperWidgetsExtension
//
//  iOS 18+ Control Center and Action Button quick-launch controls for Stepper.
//

import AppIntents
import SwiftUI
import WidgetKit

struct StartWalkControl: ControlWidget {
    static let kind = "com.borisdev.Stepper.Control.StartWalk"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: StartWorkoutControlIntent(activity: .walk)) {
                Label("control.startWalk.title", systemImage: "figure.walk")
            }
        }
        .displayName("control.startWalk.title")
        .description("control.startWalk.description")
    }
}

struct StartRunControl: ControlWidget {
    static let kind = "com.borisdev.Stepper.Control.StartRun"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: StartWorkoutControlIntent(activity: .run)) {
                Label("control.startRun.title", systemImage: "figure.run")
            }
        }
        .displayName("control.startRun.title")
        .description("control.startRun.description")
    }
}
