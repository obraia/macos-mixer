import AppKit
import CoreAudio
import Foundation

final class ProcessTapAudioRepository: SystemAudioRepository {
    private let volumeStore: AppVolumeStore
    private let engine: ProcessTapEngine

    init(volumeStore: AppVolumeStore = AppVolumeStore()) {
        self.volumeStore = volumeStore
        engine = ProcessTapEngine(gains: volumeStore.load())
    }

    // MARK: - System volume

    func fetchSystemVolume() throws -> Float {
        let device = try defaultOutputDevice()
        let values = try volumeElements(of: device).map {
            try device.read(kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput, element: $0, initial: Float32(0))
        }
        guard !values.isEmpty else { throw AudioError.propertyUnavailable }
        return values.reduce(0, +) / Float(values.count)
    }

    func setSystemVolume(_ value: Float) throws {
        let device = try defaultOutputDevice()
        let elements = volumeElements(of: device)
        guard !elements.isEmpty else { throw AudioError.propertyUnavailable }
        for element in elements {
            try device.write(kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput, element: element, value: Float32(min(max(value, 0), 1)))
        }
    }

    /// The main element when the device has one, otherwise the left and right channels.
    private func volumeElements(of device: AudioObjectID) -> [UInt32] {
        let hasVolume = { device.has(kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput, element: $0) }
        return hasVolume(kAudioObjectPropertyElementMain) ? [kAudioObjectPropertyElementMain] : [1, 2].filter(hasVolume)
    }

    // MARK: - Output devices

    /// Leaves out virtual devices, such as BlackHole or Microsoft Teams Audio: other apps use them
    /// to route sound, and choosing one here usually leaves the Mac silent. The current output is always listed.
    /// Also leaves out the private devices that `AppTap` creates for each adjusted app.
    func fetchOutputDevices() throws -> [AudioDevice] {
        let defaultDevice = try defaultOutputDevice()

        return try AudioObjectID.system.readObjectIDs(kAudioHardwarePropertyDevices)
            .compactMap { device -> AudioDevice? in
                // Devices can disappear while we iterate.
                guard let streams = try? device.readObjectIDs(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput), !streams.isEmpty,
                      let uid = try? device.readString(kAudioDevicePropertyDeviceUID), !uid.hasPrefix(AppTap.aggregateUIDPrefix),
                      let name = try? device.readString(kAudioObjectPropertyName) else {
                    return nil
                }
                let isDefault = device == defaultDevice
                let isHidden = (try? device.read(kAudioDevicePropertyIsHidden, initial: UInt32(0))) == 1
                let kind = kind(of: device)
                guard isDefault || (!isHidden && kind != .virtual) else { return nil }
                return AudioDevice(id: device, name: name, kind: kind, isDefault: isDefault)
            }
            .sorted { lhs, rhs in
                if lhs.isDefault != rhs.isDefault { return lhs.isDefault }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    func setDefaultOutputDevice(_ deviceID: AudioObjectID) throws {
        try AudioObjectID.system.write(kAudioHardwarePropertyDefaultOutputDevice, value: deviceID)

        // Keep alert sounds on the same physical device, as before.
        let transport = try? deviceID.read(kAudioDevicePropertyTransportType, initial: UInt32(0))
        if transport != kAudioDeviceTransportTypeVirtual {
            try? AudioObjectID.system.write(kAudioHardwarePropertyDefaultSystemOutputDevice, value: deviceID)
        }
    }

    private func kind(of device: AudioObjectID) -> AudioDevice.Kind {
        switch try? device.read(kAudioDevicePropertyTransportType, initial: UInt32(0)) {
        case kAudioDeviceTransportTypeBuiltIn: .builtIn
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: .bluetooth
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: .display
        case kAudioDeviceTransportTypeAirPlay: .airPlay
        case kAudioDeviceTransportTypeVirtual: .virtual
        default: .other
        }
    }

    private func defaultOutputDevice() throws -> AudioObjectID {
        try AudioObjectID.system.read(kAudioHardwarePropertyDefaultOutputDevice, initial: AudioObjectID(kAudioObjectUnknown))
    }

    // MARK: - App volumes

    func fetchRunningAppSessions() -> [AppAudioSession] {
        engine.refresh()

        let apps = (try? AppProcessResolver.resolve()) ?? [:]
        return apps.values
            .filter { !$0.runningOutputObjectIDs.isEmpty }
            .map { app in
                let volume = engine.gain(for: app.bundleIdentifier)
                return AppAudioSession(
                    bundleIdentifier: app.bundleIdentifier,
                    displayName: app.application.localizedName ?? app.bundleIdentifier,
                    processIdentifier: app.application.processIdentifier,
                    volume: volume,
                    isMuted: volume <= 0.001,
                    isControllable: true
                )
            }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    func setAppVolume(bundleIdentifier: String, volume: Float) {
        engine.setGain(volume, for: bundleIdentifier)
        volumeStore.save(volume, for: bundleIdentifier)
    }

    func fetchMixerStatus() -> AppMixerStatus {
        let issue: AppMixerStatus.Issue? = switch engine.issue {
        case .noAudioCaptured: .noAudioCaptured
        case .failed(let message): .failed(message)
        case nil: nil
        }
        return AppMixerStatus(activeTapCount: engine.activeTapCount, issue: issue)
    }
}
