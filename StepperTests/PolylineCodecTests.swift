//
//  PolylineCodecTests.swift
//  StepperTests
//
//  Verifies Google Encoded Polyline round-trip encode/decode, canonical test
//  vectors, empty/single-point edge cases, and bounded downsampling <= 65,536
//  chars for 20,000+ GPS points.
//

import CoreLocation
import Foundation
@testable import Stepper
import Testing

@Suite("PolylineCodec")
struct PolylineCodecTests {
    @Test("Matches Google Encoded Polyline reference vector")
    func canonicalGoogleVector() {
        let coords = [
            CLLocationCoordinate2D(latitude: 38.5, longitude: -120.2),
            CLLocationCoordinate2D(latitude: 40.7, longitude: -120.95),
            CLLocationCoordinate2D(latitude: 43.252, longitude: -126.453)
        ]
        let expected = "_p~iF~ps|U_ulLnnqC_mqNvxq`@"

        let encoded = PolylineCodec.encode(coords)
        #expect(encoded == expected)

        let decoded = PolylineCodec.decode(expected)
        #expect(decoded.count == coords.count)
        for (lhs, rhs) in zip(decoded, coords) {
            #expect(abs(lhs.latitude - rhs.latitude) < 1e-5)
            #expect(abs(lhs.longitude - rhs.longitude) < 1e-5)
        }
    }

    @Test("Handles empty and single-point routes cleanly")
    func emptyAndSinglePoint() {
        #expect(PolylineCodec.encode([]).isEmpty)
        #expect(PolylineCodec.decode("").isEmpty)

        let single = [CLLocationCoordinate2D(latitude: 53.90454, longitude: 27.56152)]
        let encoded = PolylineCodec.encode(single)
        #expect(!encoded.isEmpty)

        let decoded = PolylineCodec.decode(encoded)
        #expect(decoded.count == 1)
        #expect(abs(decoded[0].latitude - single[0].latitude) < 1e-5)
        #expect(abs(decoded[0].longitude - single[0].longitude) < 1e-5)
    }

    @Test("Round-trips multi-hemisphere coordinates within 1e-5 degree precision")
    func multiHemisphereRoundTrip() {
        let coords = [
            CLLocationCoordinate2D(latitude: 0.0, longitude: 0.0),
            CLLocationCoordinate2D(latitude: -33.86882, longitude: 151.20929),
            CLLocationCoordinate2D(latitude: 35.67620, longitude: 139.65030),
            CLLocationCoordinate2D(latitude: -22.90685, longitude: -43.17290),
            CLLocationCoordinate2D(latitude: 64.14658, longitude: -21.94264)
        ]
        let encoded = PolylineCodec.encode(coords)
        let decoded = PolylineCodec.decode(encoded)

        #expect(decoded.count == coords.count)
        for (lhs, rhs) in zip(decoded, coords) {
            #expect(abs(lhs.latitude - rhs.latitude) < 1e-5)
            #expect(abs(lhs.longitude - rhs.longitude) < 1e-5)
        }
    }

    @Test("Downsamples 22,000+ GPS points to strictly <= 65,536 chars while preserving endpoints")
    func downsamplingCapForTwentyThousandPlusPoints() {
        var coords: [CLLocationCoordinate2D] = []
        coords.reserveCapacity(22_000)

        for idx in 0..<22_000 {
            let angle = Double(idx) * 0.03
            let lat = 53.9 + Double(idx) * 0.00018 + sin(angle) * 0.005
            let lon = 27.5 + Double(idx) * 0.00022 + cos(angle) * 0.005
            coords.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }

        let rawEncoded = PolylineCodec.encode(coords)
        #expect(rawEncoded.count > FirestoreSyncService.maxEncodedPolylineChars)

        let bounded = FirestoreSyncService.boundedPolyline(from: rawEncoded)
        #expect(bounded != nil)
        guard let (cappedPolyline, sampledCount) = bounded else { return }

        #expect(cappedPolyline.count <= FirestoreSyncService.maxEncodedPolylineChars)
        #expect(sampledCount >= 2)
        #expect(sampledCount < coords.count)

        let decoded = PolylineCodec.decode(cappedPolyline)
        #expect(decoded.count == sampledCount)
        #expect(abs(decoded.first!.latitude - coords.first!.latitude) < 1e-5)
        #expect(abs(decoded.last!.latitude - coords.last!.latitude) < 1e-5)
    }
}
