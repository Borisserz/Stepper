//
//  ActivityType.swift
//  Stepper
//
//  Canonical workout activity enum with localization keys, SF Symbols,
//  ACSM MET values, HealthKit mapping, and GPS speed limits.
//

import Foundation
import HealthKit
import SwiftUI

nonisolated enum ActivityType: String, CaseIterable, Identifiable, Codable, Sendable {
    case walk = "Walk"
    case run = "Run"
    case hike = "Hike"
    case ride = "Ride"

    var id: String { rawValue }

    /// Canonical lowercase representation enforced by Firestore security rules.
    var firestoreRaw: String { rawValue.lowercased() }

    /// Decodes either canonical capitalized (`"Run"`) or lowercase Firestore (`"run"`) values.
    init?(firestoreRaw: String) {
        switch firestoreRaw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "walk": self = .walk
        case "run": self = .run
        case "hike": self = .hike
        case "ride": self = .ride
        default: return nil
        }
    }

    var localizedTitleKey: LocalizedStringKey {
        switch self {
        case .walk: return "activity.walk"
        case .run: return "activity.run"
        case .hike: return "activity.hike"
        case .ride: return "activity.ride"
        }
    }

    var startActionKey: LocalizedStringKey {
        switch self {
        case .walk: return "walk.action.start.walk"
        case .run: return "walk.action.start.run"
        case .hike: return "walk.action.start.hike"
        case .ride: return "walk.action.start.ride"
        }
    }

    var icon: String {
        switch self {
        case .walk: return "figure.walk"
        case .run: return "figure.run"
        case .hike: return "figure.hiking"
        case .ride: return "bicycle"
        }
    }

    /// Standard ACSM metabolic equivalent (MET) used for calorie estimation.
    var met: Double {
        switch self {
        case .walk: return 3.5
        case .run: return 9.0
        case .hike: return 5.5
        case .ride: return 6.8
        }
    }

    /// Legacy approximate burn rate retained until legacy map simulation files are removed.
    var burnRate: Double {
        switch self {
        case .walk: return 0.08
        case .run: return 0.25
        case .hike: return 0.15
        case .ride: return 0.18
        }
    }

    /// Maximum plausible outdoor speed (m/s) for GPS teleport filtering.
    var maxPlausibleSpeedMps: Double {
        switch self {
        case .walk, .run, .hike: return 15.0
        case .ride: return 30.0
        }
    }

    /// Maps the activity enum onto Apple's `HKWorkoutActivityType`.
    var healthKitActivityType: HKWorkoutActivityType {
        switch self {
        case .walk: return .walking
        case .run: return .running
        case .hike: return .hiking
        case .ride: return .cycling
        }
    }

    var distanceQuantityIdentifier: HKQuantityTypeIdentifier {
        switch self {
        case .ride: return .distanceCycling
        case .walk, .run, .hike: return .distanceWalkingRunning
        }
    }
}
