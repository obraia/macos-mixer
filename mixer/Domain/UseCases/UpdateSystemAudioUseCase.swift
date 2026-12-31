import CoreAudio

struct UpdateSystemAudioUseCase {
    private let repository: SystemAudioRepository

    init(repository: SystemAudioRepository) {
        self.repository = repository
    }

    func setSystemVolume(_ value: Float) throws {
        try repository.setSystemVolume(value)
    }

    func setDefaultOutputDevice(_ deviceID: AudioObjectID) throws {
        try repository.setDefaultOutputDevice(deviceID)
    }

    func setAppVolume(bundleIdentifier: String, volume: Float) {
        repository.setAppVolume(bundleIdentifier: bundleIdentifier, volume: volume)
    }
}
