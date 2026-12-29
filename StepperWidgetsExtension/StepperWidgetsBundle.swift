//
//  StepperWidgetsBundle.swift
//  StepperWidgetsExtension
//
//  Single @main WidgetBundle hosting Stepper's Home/Lock Screen Step Ring widget,
//  GPS Workout Live Activity + Dynamic Island, and Control Center quick launchers.
//

import SwiftUI
import WidgetKit

@main
struct StepperWidgetsBundle: WidgetBundle {
    var body: some Widget {
        StepsRingWidget()
        StepperWorkoutActivityWidget()
        StartWalkControl()
        StartRunControl()
    }
}
