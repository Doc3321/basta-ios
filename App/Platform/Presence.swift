import CoreLocation
import EponaKit
import UIKit

/// Stand presence on the employee's phone (`/v1/station/presence`, `docs/runbooks/ios-app.md`).
/// Privacy first: only after the employee agreed on the consent card, only during an open
/// shift, only whether they are at their stand. One location fix per region enter / exit and a
/// heartbeat when the app comes to the front (and every five minutes while it stays there);
/// never a route, never continuous updates, nothing stored on the phone.
///
/// Region monitoring is `CLLocationManager` + `CLCircularRegion` (the classic API; iOS keeps the
/// region and relaunches the app in the background on enter / exit, which needs "Always" but no
/// background location mode). With "When In Use" only the foreground heartbeat runs. Monitoring
/// stops when the shift closes, the employee pauses, or anyone signs out.
@MainActor
final class PresenceTracker: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let api: APIClient
    /// The current business's model (set by `AppModel`). A cold start from a region event can
    /// come before the session scope exists; the standalone model sends that reading.
    var modelProvider: (@MainActor () -> StationPresenceModel?)?
    private var standalone: StationPresenceModel?
    /// Consent given, a shift open, a stand known and permission granted.
    private var armed = false
    private var lastShiftOpen = false
    private var heartbeat: Task<Void, Never>?
    private var fixWaiters: [CheckedContinuation<PresenceFix?, Never>] = []
    private var fixGeneration = 0
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var backgroundUsers = 0

    private static let regionPrefix = "epona.presence."

    init(api: APIClient) {
        self.api = api
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    private var model: StationPresenceModel {
        if let m = modelProvider?() { return m }
        if let standalone { return standalone }
        let m = StationPresenceModel(api: api)
        standalone = m
        return m
    }

    var permission: LocationPermission {
        switch manager.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .authorizedAlways: return .always
        case .authorizedWhenInUse: return .whenInUse
        case .denied, .restricted: return .denied
        @unknown default: return .denied
        }
    }

    private var isForeground: Bool { UIApplication.shared.applicationState == .active }

    // MARK: permission (each request follows a tap on the consent card)

    func requestWhenInUse() {
        manager.requestWhenInUseAuthorization()
    }

    /// "Always" lets region monitoring work with the screen off. Asked only from its button.
    func requestAlways() {
        manager.requestAlwaysAuthorization()
    }

    // MARK: arming

    /// After the station or the presence answer changed: watch the stand while consent, an open
    /// shift and permission allow it; otherwise stop everything.
    func sync(shiftOpen: Bool) {
        lastShiftOpen = shiftOpen
        let m = model
        m.permission = permission
        guard shiftOpen, let p = m.presence, p.sharing, let stand = p.stand, m.permission.granted else {
            stop()
            return
        }
        let wasArmed = armed
        armed = true
        if m.permission == .always {
            monitor(stand, radiusM: p.radiusM)
        } else {
            stopRegions()
        }
        if wasArmed {
            startHeartbeat()
        } else {
            // The first reading, then the heartbeat (so the two don't go out together).
            Task {
                await self.send(.watch)
                self.startHeartbeat()
            }
        }
    }

    /// The shift closed, the employee paused, the business changed, or a 409 `no-open-shift`.
    func stop() {
        armed = false
        stopRegions()
        heartbeat?.cancel()
        heartbeat = nil
    }

    /// Sign-out and account deletion: stop and forget.
    func signOut() {
        stop()
        standalone?.reset()
        standalone = nil
    }

    // MARK: foreground heartbeat

    func becameActive() {
        model.permission = permission
        heartbeat?.cancel()
        heartbeat = nil
        startHeartbeat()
    }

    func enteredBackground() {
        heartbeat?.cancel()
        heartbeat = nil
    }

    private func startHeartbeat() {
        guard armed, isForeground, heartbeat == nil else { return }
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                await self?.send(.heartbeat)
                try? await Task.sleep(for: .seconds(PingThrottle.heartbeatEvery))
            }
        }
    }

    // MARK: regions

    private func regionID(_ branch: UUID) -> String { Self.regionPrefix + branch.uuidString.lowercased() }

    private func monitor(_ stand: PresenceStandOut, radiusM: Int) {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        let id = regionID(stand.branchId)
        let maxRadius = manager.maximumRegionMonitoringDistance
        var radius = CLLocationDistance(max(radiusM, 1))
        if maxRadius > 0 { radius = min(radius, maxRadius) }
        let current = manager.monitoredRegions.first { $0.identifier == id } as? CLCircularRegion
        if let current, current.radius == radius,
           current.center.latitude == stand.lat, current.center.longitude == stand.lng {
            return
        }
        stopRegions()
        let center = CLLocationCoordinate2D(latitude: stand.lat, longitude: stand.lng)
        let region = CLCircularRegion(center: center, radius: radius, identifier: id)
        region.notifyOnEntry = true
        region.notifyOnExit = true
        manager.startMonitoring(for: region)
    }

    private func stopRegions() {
        for region in manager.monitoredRegions where region.identifier.hasPrefix(Self.regionPrefix) {
            manager.stopMonitoring(for: region)
        }
    }

    private func regionEvent(_ identifier: String, _ trigger: PresenceTrigger) async {
        guard identifier.hasPrefix(Self.regionPrefix) else { return }
        await send(trigger)
    }

    // MARK: one reading

    private func send(_ trigger: PresenceTrigger) async {
        if trigger == .heartbeat && !isForeground { return }
        let m = model
        if let p = m.presence, !p.sharing { return }
        let now = Date()
        // Spare the fix (battery) when the throttle would drop the reading anyway.
        if trigger == .heartbeat {
            if let last = m.throttle.lastSent, now.timeIntervalSince(last) < PingThrottle.repeatWindow { return }
        } else if !m.throttle.shouldSend(trigger, at: now, inside: nil) {
            return
        }
        beginBackground()
        defer { endBackground() }
        guard let reading = await fix() else { return }
        let result = await m.ping(reading, trigger: trigger)
        switch result {
        case .noOpenShift, .notSharing:
            stop()
        case .sent, .throttled, .failed:
            break
        }
    }

    /// One fix (`requestLocation`), or the last known one if it is recent, within the timeout.
    private func fix(timeout: Duration = .seconds(15)) async -> PresenceFix? {
        guard permission.granted else { return nil }
        return await withCheckedContinuation { (cont: CheckedContinuation<PresenceFix?, Never>) in
            fixWaiters.append(cont)
            guard fixWaiters.count == 1 else { return }
            fixGeneration += 1
            let generation = fixGeneration
            manager.requestLocation()
            Task { [weak self] in
                try? await Task.sleep(for: timeout)
                self?.timeoutFix(generation)
            }
        }
    }

    private func timeoutFix(_ generation: Int) {
        guard generation == fixGeneration, !fixWaiters.isEmpty else { return }
        finishFix(nil)
    }

    private func finishFix(_ fix: PresenceFix?) {
        let value = fix ?? recentKnown()
        let waiters = fixWaiters
        fixWaiters = []
        for waiter in waiters { waiter.resume(returning: value) }
    }

    /// The manager's last fix when it is under two minutes old.
    private func recentKnown() -> PresenceFix? {
        guard let last = manager.location, Date().timeIntervalSince(last.timestamp) < 120 else { return nil }
        return PresenceFix(lat: last.coordinate.latitude, lng: last.coordinate.longitude,
                           accuracyM: last.horizontalAccuracy, at: last.timestamp)
    }

    // MARK: background time for a region event

    private func beginBackground() {
        backgroundUsers += 1
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "epona.presence") { [weak self] in
            MainActor.assumeIsolated { self?.expireBackground() }
        }
    }

    private func endBackground() {
        backgroundUsers = max(0, backgroundUsers - 1)
        guard backgroundUsers == 0 else { return }
        expireBackground()
    }

    private func expireBackground() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func authorizationChanged() {
        model.permission = permission
        sync(shiftOpen: lastShiftOpen)
    }

    // MARK: CLLocationManagerDelegate (called on the main thread; values hop as plain data)

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        let fix = PresenceFix(lat: last.coordinate.latitude, lng: last.coordinate.longitude,
                              accuracyM: last.horizontalAccuracy, at: last.timestamp)
        Task { @MainActor in self.finishFix(fix) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        Task { @MainActor in self.finishFix(nil) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.authorizationChanged() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        let id = region.identifier
        Task { @MainActor in await self.regionEvent(id, .regionEnter) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        let id = region.identifier
        Task { @MainActor in await self.regionEvent(id, .regionExit) }
    }

    nonisolated func locationManager(
        _ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: any Error
    ) {}
}
