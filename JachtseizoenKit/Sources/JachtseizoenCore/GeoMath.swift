import Foundation

public enum GeoMath {
    public static let earthRadiusMeters: Double = 6_371_000.0

    public static func distanceMeters(from start: Coordinate, to end: Coordinate) -> Double {
        let dLat = (end.latitude - start.latitude) * .pi / 180.0
        let dLon = (end.longitude - start.longitude) * .pi / 180.0
        let lat1 = start.latitude * .pi / 180.0
        let lat2 = end.latitude * .pi / 180.0

        let sinLat = sin(dLat / 2.0)
        let sinLon = sin(dLon / 2.0)
        let h = sinLat * sinLat + cos(lat1) * cos(lat2) * sinLon * sinLon
        return 2.0 * earthRadiusMeters * asin(min(1.0, sqrt(h)))
    }

    public static func bearingDegrees(from start: Coordinate, to end: Coordinate) -> Double {
        let lat1 = start.latitude * .pi / 180.0
        let lat2 = end.latitude * .pi / 180.0
        let dLon = (end.longitude - start.longitude) * .pi / 180.0

        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let raw = atan2(y, x) * 180.0 / .pi
        return (raw + 360.0).truncatingRemainder(dividingBy: 360.0)
    }

    public static func compassDirectionDutch(degrees: Double) -> String {
        let normalized = (degrees.truncatingRemainder(dividingBy: 360.0) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let directions = ["N", "NO", "O", "ZO", "Z", "ZW", "W", "NW"]
        let index = Int((normalized + 22.5) / 45.0) % directions.count
        return directions[index]
    }

    public static func interpolate(from start: Coordinate, to end: Coordinate, fraction: Double) -> Coordinate {
        let t = max(0.0, min(1.0, fraction))
        return Coordinate(
            latitude: start.latitude + (end.latitude - start.latitude) * t,
            longitude: start.longitude + (end.longitude - start.longitude) * t,
            accuracyMeters: start.accuracyMeters ?? 8.0,
            timestamp: end.timestamp ?? start.timestamp
        )
    }

    public static func move(from start: Coordinate, bearingDegrees: Double, distanceMeters: Double) -> Coordinate {
        let angularDistance = distanceMeters / earthRadiusMeters
        let bearingRad = bearingDegrees * .pi / 180.0
        let lat1 = start.latitude * .pi / 180.0
        let lon1 = start.longitude * .pi / 180.0

        let lat2 = asin(
            sin(lat1) * cos(angularDistance) + cos(lat1) * sin(angularDistance) * cos(bearingRad)
        )
        let lon2 = lon1 + atan2(
            sin(bearingRad) * sin(angularDistance) * cos(lat1),
            cos(angularDistance) - sin(lat1) * sin(lat2)
        )

        return Coordinate(
            latitude: lat2 * 180.0 / .pi,
            longitude: lon2 * 180.0 / .pi,
            accuracyMeters: start.accuracyMeters ?? 8.0,
            timestamp: start.timestamp
        )
    }

    public static func formatDistanceDutch(_ meters: Double) -> String {
        if meters < 1000 {
            return "\(Int(meters.rounded())) m"
        }
        let km = meters / 1000.0
        let formatted = String(format: "%.1f", km).replacingOccurrences(of: ".", with: ",")
        return "\(formatted) km"
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(ceil(seconds)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}
