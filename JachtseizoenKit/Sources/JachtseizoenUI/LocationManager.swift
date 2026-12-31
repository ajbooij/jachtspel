import Foundation
import CoreLocation
import Observation
import JachtseizoenCore

@Observable
@MainActor
public final class LocationManager: NSObject {
    public private(set) var latestCoordinate: Coordinate?
    public private(set) var authorizationStatus: CLAuthorizationStatus
    public private(set) var isTracking = false
    public private(set) var lastError: String?

    public var onLocationUpdate: ((Coordinate) -> Void)?

    private let manager: CLLocationManager
    private var wantsBackgroundUpdates = false

    public override init() {
        let manager = CLLocationManager()
        self.manager = manager
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5
    }

    public var isAuthorized: Bool {
        #if os(iOS)
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
        #else
        authorizationStatus == .authorizedAlways || authorizationStatus == .authorized
        #endif
    }

    public func requestPermission() {
        #if os(iOS)
        if authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if authorizationStatus == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }
        #else
        if authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        #endif
    }

    public func startTracking(backgroundEnabled: Bool = false) {
        wantsBackgroundUpdates = backgroundEnabled
        if !isAuthorized {
            requestPermission()
        }
        #if os(iOS)
        manager.pausesLocationUpdatesAutomatically = false
        if backgroundEnabled && authorizationStatus == .authorizedAlways {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
        }
        #endif
        manager.startUpdatingLocation()
        isTracking = true
    }

    public func stopTracking() {
        wantsBackgroundUpdates = false
        manager.stopUpdatingLocation()
        #if os(iOS)
        manager.allowsBackgroundLocationUpdates = false
        manager.showsBackgroundLocationIndicator = false
        #endif
        isTracking = false
    }

    fileprivate func handleUpdatedCoordinate(_ coordinate: Coordinate) {
        latestCoordinate = coordinate
        lastError = nil
        onLocationUpdate?(coordinate)
    }

    fileprivate func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        authorizationStatus = status
        #if os(iOS)
        if status == .authorizedAlways && isTracking && wantsBackgroundUpdates {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
        }
        #endif
    }

    fileprivate func handleError(_ message: String) {
        lastError = message
    }
}

extension LocationManager: CLLocationManagerDelegate {
    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        let coord = Coordinate(
            latitude: latest.coordinate.latitude,
            longitude: latest.coordinate.longitude,
            accuracyMeters: max(0, latest.horizontalAccuracy),
            timestamp: latest.timestamp
        )
        Task { @MainActor [weak self] in
            self?.handleUpdatedCoordinate(coord)
        }
    }

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            self?.handleAuthorizationChange(status)
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor [weak self] in
            self?.handleError(message)
        }
    }
}
