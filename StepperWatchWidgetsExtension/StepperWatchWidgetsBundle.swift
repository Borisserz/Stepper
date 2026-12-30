//
//  StepperWatchWidgetsBundle.swift
//  StepperWatchWidgetsExtension
//
//  Entry point for Stepper Apple Watch WidgetKit complications and Smart Stack widget.
//

import SwiftUI
import WidgetKit

@main
struct StepperWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        StepperWatchStepsComplication()
        StepperWatchSmartStackWidget()
    }
}
