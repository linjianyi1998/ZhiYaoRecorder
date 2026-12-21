import Foundation
import CoreLocation

final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationService()

    @Published var lastLocationText: String = ""
    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var shouldReverseGeocode: Bool = true

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func requestAndFetch(reverseGeocode: Bool) {
        self.shouldReverseGeocode = reverseGeocode
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse || status == .authorizedAlways {
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        if shouldReverseGeocode {
            geocoder.reverseGeocodeLocation(loc) { [weak self] placemarks, _ in
                if let p = placemarks?.first {
                    let parts = [p.locality, p.subLocality, p.name].compactMap { $0 }
                    let text = parts.joined(separator: " · ")
                    DispatchQueue.main.async {
                        self?.lastLocationText = text.isEmpty ? String(format: "%.4f, %.4f", loc.coordinate.latitude, loc.coordinate.longitude) : text
                    }
                } else {
                    DispatchQueue.main.async {
                        self?.lastLocationText = String(format: "%.4f, %.4f", loc.coordinate.latitude, loc.coordinate.longitude)
                    }
                }
            }
        } else {
            lastLocationText = String(format: "%.4f, %.4f", loc.coordinate.latitude, loc.coordinate.longitude)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 静默忽略定位失败，避免干扰录音流程
    }
}
