//
//  StepperAppCheckFactory.swift
//  Stepper
//
//  App Check provider factory for the shared `serzhanovich-ecosystem-ce700`
//  Firebase project. Uses AppCheckDebugProvider in DEBUG builds and prefers
//  App Attest (falling back to DeviceCheck on unsupported hardware) in Release.
//

import DeviceCheck
import Foundation

#if canImport(FirebaseCore)
import FirebaseCore
#endif
#if canImport(FirebaseAppCheck)
import FirebaseAppCheck
#endif

#if canImport(FirebaseCore) && canImport(FirebaseAppCheck)
nonisolated final class StepperAppCheckFactory: NSObject, AppCheckProviderFactory {
    nonisolated func createProvider(with app: FirebaseApp) -> (any AppCheckProvider)? {
        #if DEBUG
        return AppCheckDebugProvider(app: app)
        #else
        if DCAppAttestService.shared.isSupported {
            return AppAttestProvider(app: app)
        }
        return DeviceCheckProvider(app: app)
        #endif
    }
}
#endif
