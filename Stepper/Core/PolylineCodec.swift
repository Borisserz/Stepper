//
//  PolylineCodec.swift
//  Stepper
//
//  Google Encoded Polyline Algorithm Format (1e-5 degree precision) for compact
//  route persistence in SwiftData and Firestore.
//

import CoreLocation
import Foundation

typealias GooglePolylineCodec = PolylineCodec

nonisolated enum PolylineCodec {
    private static let scale: Double = 1e5

    static func encode(_ coordinates: [CLLocationCoordinate2D]) -> String {
        guard !coordinates.isEmpty else { return "" }
        var output = ""
        output.reserveCapacity(coordinates.count * 6)

        var previousLat = 0
        var previousLon = 0

        for coordinate in coordinates {
            guard coordinate.latitude.isFinite, coordinate.longitude.isFinite else { continue }
            let lat = Int((coordinate.latitude * scale).rounded())
            let lon = Int((coordinate.longitude * scale).rounded())

            encodeSigned(lat - previousLat, into: &output)
            encodeSigned(lon - previousLon, into: &output)

            previousLat = lat
            previousLon = lon
        }

        return output
    }

    static func decode(_ encoded: String) -> [CLLocationCoordinate2D] {
        guard !encoded.isEmpty else { return [] }
        let bytes = Array(encoded.utf8)
        var coordinates: [CLLocationCoordinate2D] = []
        coordinates.reserveCapacity(max(4, bytes.count / 6))

        var index = 0
        var lat = 0
        var lon = 0

        while index < bytes.count {
            guard let dLat = decodeSigned(from: bytes, index: &index),
                  let dLon = decodeSigned(from: bytes, index: &index) else {
                break
            }
            lat += dLat
            lon += dLon
            coordinates.append(
                CLLocationCoordinate2D(
                    latitude: Double(lat) / scale,
                    longitude: Double(lon) / scale
                )
            )
        }

        return coordinates
    }

    // MARK: - Internals

    private static func encodeSigned(_ value: Int, into output: inout String) {
        var encoded = value < 0 ? ~(value << 1) : (value << 1)
        while encoded >= 0x20 {
            let chunk = (0x20 | (encoded & 0x1F)) + 63
            if let scalar = UnicodeScalar(chunk) {
                output.unicodeScalars.append(scalar)
            }
            encoded >>= 5
        }
        if let scalar = UnicodeScalar(encoded + 63) {
            output.unicodeScalars.append(scalar)
        }
    }

    private static func decodeSigned(from bytes: [UInt8], index: inout Int) -> Int? {
        var result = 0
        var shift = 0

        while index < bytes.count {
            let raw = Int(bytes[index]) - 63
            index += 1
            if raw < 0 { return nil }
            result |= (raw & 0x1F) << shift
            shift += 5
            if shift > 60 { return nil }
            if raw < 0x20 {
                let delta = (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
                return delta
            }
        }

        return nil
    }
}
