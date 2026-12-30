//
//  SisterAppsCatalog.swift
//  Stepper
//
//  Metadata and URL-scheme launcher for Boris's connected fitness ecosystem apps
//  (`WorkoutTracker` and `FoodTracker`), backed by `LSApplicationQueriesSchemes`.
//

import SwiftUI
import UIKit

struct SisterAppInfo: Identifiable {
    let id: String
    let name: String
    let subtitleKey: LocalizedStringKey
    let iconName: String
    let accentColor: Color
    let urlScheme: String
    let appStoreURL: URL

    var launchURL: URL? {
        URL(string: "\(urlScheme)://")
    }
}

enum SisterAppsCatalog {
    static let workoutTracker = SisterAppInfo(
        id: "workouttracker",
        name: "WorkoutTracker",
        subtitleKey: "ecosystem.app.workoutTracker.subtitle",
        iconName: "dumbbell.fill",
        accentColor: StepperPalette.wayfinderBlue,
        urlScheme: "workouttracker",
        appStoreURL: URL(string: "https://apps.apple.com/app/id6774895106")!
    )

    static let foodTracker = SisterAppInfo(
        id: "foodtracker",
        name: "FoodTracker",
        subtitleKey: "ecosystem.app.foodTracker.subtitle",
        iconName: "fork.knife.circle.fill",
        accentColor: StepperPalette.emerald,
        urlScheme: "foodtracker",
        appStoreURL: URL(string: "https://apps.apple.com/app/id6778506345")!
    )

    static let all: [SisterAppInfo] = [workoutTracker, foodTracker]

    @MainActor
    static func isInstalled(_ app: SisterAppInfo) -> Bool {
        guard let url = app.launchURL else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    @MainActor
    static func open(_ app: SisterAppInfo) {
        if isInstalled(app), let url = app.launchURL {
            UIApplication.shared.open(url)
        } else {
            UIApplication.shared.open(app.appStoreURL)
        }
    }
}
