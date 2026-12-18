import Foundation
import CoreLocation

/// Oynanan yerler: her yeni yer "fethedilen taht" sayılır ve puan çarpanını artırır.
struct Place: Codable, Identifiable {
    var id: String          // ~1 km'lik kaba hücre, ör. "49.35,10.48"
    var label: String
    var bestWave: Int
    var score: Int
}

final class PlaceStore: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var places: [Place] = []
    @Published var currentID: String = "bilinmeyen"
    @Published var status: String = "Konum aranıyor…"
    @Published var pendingBonus: Int = 0

    private let mgr = CLLocationManager()
    private let key = "taht_places"

    override init() {
        super.init()
        if let d = UserDefaults.standard.data(forKey: key),
           let p = try? JSONDecoder().decode([Place].self, from: d) {
            places = p
        }
        mgr.delegate = self
        mgr.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var current: Place? { places.first { $0.id == currentID } }
    var currentLabel: String { current?.label ?? "Bilinmeyen yer" }
    var totalScore: Int { places.reduce(0) { $0 + $1.score } }

    /// İlk yerde x1, her yeni yerde +0,25, en çok x5.
    var multiplier: Double {
        let n = max(1, places.count)
        return min(5.0, 1.0 + 0.25 * Double(n - 1))
    }

    func locate() {
        switch mgr.authorizationStatus {
        case .notDetermined:
            mgr.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            mgr.requestLocation()
        default:
            status = "Konum izni yok"
            ensure(id: "bilinmeyen", label: "Bilinmeyen yer")
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        if s == .authorizedWhenInUse || s == .authorizedAlways {
            manager.requestLocation()
        } else if s == .denied || s == .restricted {
            status = "Konum izni yok"
            ensure(id: "bilinmeyen", label: "Bilinmeyen yer")
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let lat = (loc.coordinate.latitude * 100).rounded() / 100
        let lon = (loc.coordinate.longitude * 100).rounded() / 100
        let cell = String(format: "%.2f,%.2f", lat, lon)
        ensure(id: cell, label: cell)
        status = ""
        CLGeocoder().reverseGeocodeLocation(loc) { [weak self] marks, _ in
            guard let self = self, let m = marks?.first else { return }
            let name = m.subLocality ?? m.locality ?? m.administrativeArea
            guard let n = name else { return }
            DispatchQueue.main.async {
                if let i = self.places.firstIndex(where: { $0.id == cell }) {
                    self.places[i].label = n
                    self.save()
                }
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        status = "Konum alınamadı"
        ensure(id: "bilinmeyen", label: "Bilinmeyen yer")
    }

    private func ensure(id: String, label: String) {
        if !places.contains(where: { $0.id == id }) {
            // "Bilinmeyen yer" konum bulununca gerçek yere dönüşsün diye bonus vermez.
            let isReal = id != "bilinmeyen"
            places.append(Place(id: id, label: label, bestWave: 0, score: 0))
            if isReal { pendingBonus = 500 }
            save()
        }
        currentID = id
    }

    /// Yeni yerde ilk oyunun bir kerelik fetih bonusu.
    func takeBonus() -> Int {
        let b = pendingBonus
        pendingBonus = 0
        return b
    }

    func commit(score: Int, wave: Int) {
        if !places.contains(where: { $0.id == currentID }) {
            places.append(Place(id: currentID, label: "Bilinmeyen yer", bestWave: 0, score: 0))
        }
        if let i = places.firstIndex(where: { $0.id == currentID }) {
            places[i].score += score
            places[i].bestWave = max(places[i].bestWave, wave)
        }
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(places) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }
}
