//
//  StepperDeepLink.swift
//  StepperShared
//
//  Canonical `stepper://` deep link routes shared between widgets, Control Center,
//  Live Activities, AppIntents, and the host app router.
//

import Foundation

nonisolated enum StepperWorkoutKind: String, CaseIterable, Codable, Sendable {
    case walk
    case run
    case hike
    case ride

    init?(rawActivity: String) {
        self.init(rawValue: rawActivity.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    var sfSymbolName: String {
        switch self {
        case .walk: return "figure.walk"
        case .run: return "figure.run"
        case .hike: return "figure.hiking"
        case .ride: return "bicycle"
        }
    }
}

nonisolated enum StepperDeepLink: Equatable, Sendable {
    static let scheme = "stepper"

    case startWorkout(StepperWorkoutKind)
    case activeWorkout
    case today
    case steps
    case progress
    case expeditions

    var url: URL {
        switch self {
        case .startWorkout(let kind):
            return URL(string: "\(Self.scheme)://start-workout?type=\(kind.rawValue)")!
        case .activeWorkout:
            return URL(string: "\(Self.scheme)://active-workout")!
        case .today:
            return URL(string: "\(Self.scheme)://today")!
        case .steps:
            return URL(string: "\(Self.scheme)://steps")!
        case .progress:
            return URL(string: "\(Self.scheme)://progress")!
        case .expeditions:
            return URL(string: "\(Self.scheme)://expeditions")!
        }
    }

    init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let host = (components.host ?? "").lowercased()
        switch host {
        case "start-workout":
            let rawType = components.queryItems?.first(where: { $0.name.lowercased() == "type" })?.value ?? "walk"
            let kind = StepperWorkoutKind(rawActivity: rawType) ?? .walk
            self = .startWorkout(kind)
        case "active-workout":
            self = .activeWorkout
        case "today", "":
            self = .today
        case "steps":
            self = .steps
        case "progress":
            self = .progress
        case "expeditions":
            self = .expeditions
        default:
            return nil
        }
    }
}
