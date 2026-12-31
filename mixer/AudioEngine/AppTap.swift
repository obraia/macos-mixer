import CoreAudio
import Foundation
import Synchronization

/// Captures one app's audio, silences the original, and plays it back with a gain.
///
/// The tap and the output device live in one private aggregate device, so input and output
/// arrive in the same IO callback on the same clock. If this process dies, Core Audio
/// destroys the tap and the app goes back to playing normally.
nonisolated final class AppTap {
    /// Identifies the private devices created here. Other apps cannot see them, but this one can.
    static let aggregateUIDPrefix = "obraia.mixer.tap."

    let deviceUID: String
    private(set) var processObjectIDs: [AudioObjectID]
    let renderer: GainRenderer

    private let description: CATapDescription
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?

    init(name: String, processObjectIDs: [AudioObjectID], deviceID: AudioObjectID, deviceUID: String, gain: Float) throws {
        self.processObjectIDs = processObjectIDs
        self.deviceUID = deviceUID
        renderer = GainRenderer(targetGain: gain)

        description = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        description.name = "Mixer – \(name)"
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped

        do {
            try check(AudioHardwareCreateProcessTap(description, &tapID))
            let composition = try Self.aggregateComposition(name: name, deviceID: deviceID, deviceUID: deviceUID, tapUUID: description.uuid)
            try check(AudioHardwareCreateAggregateDevice(composition as CFDictionary, &aggregateID))
            // The renderer outlives the IO proc: both are released only after invalidate().
            try check(AudioDeviceCreateIOProcID(aggregateID, gainRendererIOProc, Unmanaged.passUnretained(renderer).toOpaque(), &ioProcID))
            try disableDeviceInputStreams()
            try check(AudioDeviceStart(aggregateID, ioProcID))
        } catch {
            invalidate()
            throw error
        }
    }

    deinit {
        invalidate()
    }

    /// Follows helper processes that come and go without interrupting playback.
    func updateProcesses(_ ids: [AudioObjectID]) throws {
        guard ids != processObjectIDs else { return }
        description.processes = ids
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyDescription, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var reference = Unmanaged.passUnretained(description)
        try check(AudioObjectSetPropertyData(tapID, &address, 0, nil, UInt32(MemoryLayout.size(ofValue: reference)), &reference))
        processObjectIDs = ids
    }

    func invalidate() {
        if let ioProcID {
            AudioDeviceStop(aggregateID, ioProcID)
            AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
            self.ioProcID = nil
        }
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = kAudioObjectUnknown
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = kAudioObjectUnknown
        }
    }

    private static func aggregateComposition(name: String, deviceID: AudioObjectID, deviceUID: String, tapUUID: UUID) throws -> [String: Any] {
        var composition: [String: Any]
        let transport = (try? deviceID.read(kAudioDevicePropertyTransportType, initial: UInt32(0))) ?? 0

        if transport == kAudioDeviceTransportTypeAggregate,
           let existing = try deviceID.readCFObject(kAudioAggregateDevicePropertyComposition) as? [String: Any] {
            // Aggregates cannot be nested, so mirror a multi-output device's own layout.
            composition = existing
        } else {
            composition = [
                kAudioAggregateDeviceMainSubDeviceKey: deviceUID,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: deviceUID]]
            ]
        }

        composition[kAudioAggregateDeviceNameKey] = "Mixer – \(name)"
        composition[kAudioAggregateDeviceUIDKey] = aggregateUIDPrefix + tapUUID.uuidString
        composition[kAudioAggregateDeviceIsPrivateKey] = true
        composition[kAudioAggregateDeviceTapAutoStartKey] = true
        composition[kAudioAggregateDeviceTapListKey] = [[
            kAudioSubTapUIDKey: tapUUID.uuidString,
            kAudioSubTapDriftCompensationKey: true
        ]]
        return composition
    }

    /// Headsets expose a microphone on the same device. Only the tap (the last input stream)
    /// is needed, so leave the others off instead of opening the user's microphone.
    private func disableDeviceInputStreams() throws {
        let streamCount = try aggregateID.readObjectIDs(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput).count
        guard streamCount > 1, let ioProcID else { return }

        let flagsOffset = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn)!
        let size = flagsOffset + streamCount * MemoryLayout<UInt32>.size
        let raw = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<AudioHardwareIOProcStreamUsage>.alignment)
        defer { raw.deallocate() }

        raw.storeBytes(of: unsafeBitCast(ioProcID, to: UnsafeMutableRawPointer.self), as: UnsafeMutableRawPointer.self)
        raw.storeBytes(of: UInt32(streamCount), toByteOffset: MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mNumberStreams)!, as: UInt32.self)
        for index in 0..<streamCount {
            raw.storeBytes(of: index == streamCount - 1 ? 1 : 0, toByteOffset: flagsOffset + index * MemoryLayout<UInt32>.size, as: UInt32.self)
        }

        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyIOProcStreamUsage, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        try check(AudioObjectSetPropertyData(aggregateID, &address, 0, nil, UInt32(size), raw))
    }
}

/// Realtime side of `AppTap`. `render` runs on the audio thread: no locks, no allocation.
nonisolated final class GainRenderer: Sendable {
    private let targetGainBits: Atomic<UInt32>
    private let currentGainBits = Atomic<UInt32>(Float(1).bitPattern) // Written only by the audio thread.
    private let didReceiveAudio = Atomic<Bool>(false)

    init(targetGain: Float) {
        targetGainBits = Atomic(targetGain.bitPattern)
    }

    func setGain(_ gain: Float) {
        targetGainBits.store(gain.bitPattern, ordering: .relaxed)
    }

    /// False until a non-zero sample arrives. Without the capture permission macOS delivers only zeros.
    var hasReceivedAudio: Bool {
        didReceiveAudio.load(ordering: .relaxed)
    }

    func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        for buffer in outputs {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }

        // The tap's stream always follows the device's own input streams.
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let source = inputs.last, source.mNumberChannels > 0,
              let samples = source.mData?.assumingMemoryBound(to: Float.self) else { return }

        let sourceChannels = Int(source.mNumberChannels)
        let sourceFrames = Int(source.mDataByteSize) / (MemoryLayout<Float>.size * sourceChannels)
        guard sourceFrames > 0 else { return }

        if !didReceiveAudio.load(ordering: .relaxed) {
            for index in 0..<(sourceFrames * sourceChannels) where samples[index] != 0 {
                didReceiveAudio.store(true, ordering: .relaxed)
                break
            }
        }

        // Ramp across the buffer so slider moves do not click.
        let start = Float(bitPattern: currentGainBits.load(ordering: .relaxed))
        let target = Float(bitPattern: targetGainBits.load(ordering: .relaxed))
        let step = (target - start) / Float(sourceFrames)
        currentGainBits.store(target.bitPattern, ordering: .relaxed)

        let totalChannels = outputs.reduce(0) { $0 + Int($1.mNumberChannels) }
        var firstChannel = 0

        for buffer in outputs {
            let channels = Int(buffer.mNumberChannels)
            defer { firstChannel += channels }
            guard channels > 0, let destination = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let frames = min(sourceFrames, Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels))

            for channel in 0..<channels {
                let deviceChannel = firstChannel + channel
                guard deviceChannel < 2 else { break }

                for frame in 0..<frames {
                    let gain = start + step * Float(frame + 1)
                    let left = samples[frame * sourceChannels]
                    let right = sourceChannels > 1 ? samples[frame * sourceChannels + 1] : left
                    let sample = totalChannels == 1 ? (left + right) * 0.5 : (deviceChannel == 0 ? left : right)
                    destination[frame * channels + channel] = sample * gain
                }
            }
        }
    }
}

nonisolated private func gainRendererIOProc(
    _ device: AudioObjectID,
    _ now: UnsafePointer<AudioTimeStamp>,
    _ input: UnsafePointer<AudioBufferList>,
    _ inputTime: UnsafePointer<AudioTimeStamp>,
    _ output: UnsafeMutablePointer<AudioBufferList>,
    _ outputTime: UnsafePointer<AudioTimeStamp>,
    _ clientData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let clientData else { return noErr }
    Unmanaged<GainRenderer>.fromOpaque(clientData).takeUnretainedValue().render(input: input, output: output)
    return noErr
}
