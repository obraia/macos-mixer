import AppKit
import CoreAudio
import Foundation

/// Owns one `AppTap` per app whose volume is below 100%. Apps at 100% are left untouched.
nonisolated final class ProcessTapEngine: @unchecked Sendable {
    enum Issue: Equatable {
        case noAudioCaptured
        case failed(String)
    }

    private struct ActiveTap {
        let tap: AppTap
        let followsDefaultDevice: Bool
        var playingSince: Date?
    }

    /// Serializes tap creation and teardown. Core Audio may block here while macOS shows
    /// the permission prompt, so callers never wait on this queue.
    private let queue = DispatchQueue(label: "obraia.mixer.process-taps", qos: .userInitiated)
    private var taps: [String: ActiveTap] = [:] // Only touched on `queue`.
    private var isCaptureConfirmed = false // Only touched on `queue`.

    private let lock = NSLock()
    private var gains: [String: Float]
    private var currentIssue: Issue?
    private var tapCount = 0

    /// Saved gains take effect on the first `refresh()`.
    init(gains: [String: Float] = [:]) {
        self.gains = gains.filter { $0.value < 1 }.mapValues { max($0, 0) }

        let selectors = [
            kAudioHardwarePropertyProcessObjectList,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDevices
        ]
        for selector in selectors {
            listen(to: selector) { $0.reconcile() }
        }
        listen(to: kAudioHardwarePropertyServiceRestarted) { engine in
            // Every object ID is stale after coreaudiod restarts.
            engine.taps.removeAll()
            engine.reconcile()
        }
    }

    var issue: Issue? { lock.withLock { currentIssue } }
    var activeTapCount: Int { lock.withLock { tapCount } }

    func gain(for bundleIdentifier: String) -> Float {
        lock.withLock { gains[bundleIdentifier] ?? 1 }
    }

    func setGain(_ gain: Float, for bundleIdentifier: String) {
        let clamped = min(max(gain, 0), 1)
        lock.withLock { gains[bundleIdentifier] = clamped < 1 ? clamped : nil }
        queue.async { [self] in
            // Keep an existing tap even at 100% so dragging through the end does not rebuild it.
            // The next refresh removes it.
            if let active = taps[bundleIdentifier] {
                active.tap.renderer.setGain(clamped)
            } else {
                reconcile()
            }
        }
    }

    /// Re-checks which processes and devices each app is using.
    func refresh() {
        queue.async { [self] in reconcile() }
    }

    // MARK: - Runs on `queue`

    private func reconcile() {
        let wanted = lock.withLock { gains }
        guard !wanted.isEmpty || !taps.isEmpty else { return }

        var failure: Issue?
        do {
            let apps = try AppProcessResolver.resolve()
            for bundleIdentifier in taps.keys where wanted[bundleIdentifier] == nil || apps[bundleIdentifier] == nil {
                taps[bundleIdentifier] = nil
            }

            for (bundleIdentifier, gain) in wanted {
                guard let app = apps[bundleIdentifier] else { continue }
                do {
                    try update(app: app, gain: gain)
                } catch {
                    taps[bundleIdentifier] = nil
                    failure = .failed(error.localizedDescription)
                }
            }
        } catch {
            failure = .failed(error.localizedDescription)
        }

        if taps.values.contains(where: { $0.tap.renderer.hasReceivedAudio }) {
            isCaptureConfirmed = true
        }
        let isSilent = !isCaptureConfirmed && taps.values.contains { active in
            active.playingSince.map { Date().timeIntervalSince($0) > 3 } ?? false
        }

        lock.withLock {
            currentIssue = failure ?? (isSilent ? .noAudioCaptured : nil)
            tapCount = taps.count
        }
    }

    private func update(app: AppProcessResolver.AppProcesses, gain: Float) throws {
        let (device, isDefault) = try outputDevice(for: app)
        let uid = try device.readString(kAudioDevicePropertyDeviceUID)

        // A paused app reports no device. Keep the one it had chosen until it plays again.
        let isPlaying = !app.runningOutputObjectIDs.isEmpty
        if var active = taps[app.bundleIdentifier],
           active.tap.deviceUID == uid || (!isPlaying && !active.followsDefaultDevice) {
            try active.tap.updateProcesses(app.processObjectIDs)
            active.tap.renderer.setGain(gain)
            active.playingSince = isPlaying ? (active.playingSince ?? Date()) : nil
            taps[app.bundleIdentifier] = active
            return
        }

        taps[app.bundleIdentifier] = nil
        let tap = try AppTap(
            name: app.application.localizedName ?? app.bundleIdentifier,
            processObjectIDs: app.processObjectIDs,
            deviceID: device,
            deviceUID: uid,
            gain: gain
        )
        taps[app.bundleIdentifier] = ActiveTap(tap: tap, followsDefaultDevice: isDefault, playingSince: isPlaying ? Date() : nil)
    }

    /// Plays back on the device the app chose, which is not always the system default.
    private func outputDevice(for app: AppProcessResolver.AppProcesses) throws -> (id: AudioObjectID, isDefault: Bool) {
        let defaultDevice = try AudioObjectID.system.read(kAudioHardwarePropertyDefaultOutputDevice, initial: AudioObjectID(kAudioObjectUnknown))
        let devices = app.runningOutputObjectIDs.flatMap {
            (try? $0.readObjectIDs(kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeOutput)) ?? []
        }
        guard let chosen = devices.first, !devices.contains(defaultDevice) else { return (defaultDevice, true) }
        return (chosen, false)
    }

    private func listen(to selector: AudioObjectPropertySelector, _ action: @escaping @Sendable (ProcessTapEngine) -> Void) {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(.system, &address, queue) { [weak self] _, _ in
            if let self { action(self) }
        }
    }
}
