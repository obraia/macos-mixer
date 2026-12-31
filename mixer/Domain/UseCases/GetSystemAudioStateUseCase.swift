import Foundation

struct MixerState {
    let systemVolume: Float
    let systemVolumeAvailable: Bool
    let outputDevices: [AudioDevice]
    let appSessions: [AppAudioSession]
    let mixerStatus: AppMixerStatus
}

struct GetSystemAudioStateUseCase {
    private let repository: SystemAudioRepository

    init(repository: SystemAudioRepository) {
        self.repository = repository
    }

    func execute() throws -> MixerState {
        let systemVolume: Float
        let systemVolumeAvailable: Bool
        do {
            systemVolume = try repository.fetchSystemVolume()
            systemVolumeAvailable = true
        } catch AudioError.propertyUnavailable {
            // Some virtual output devices do not expose software volume.
            systemVolume = 0
            systemVolumeAvailable = false
        }

        return MixerState(
            systemVolume: systemVolume,
            systemVolumeAvailable: systemVolumeAvailable,
            outputDevices: try repository.fetchOutputDevices(),
            appSessions: repository.fetchRunningAppSessions(),
            mixerStatus: repository.fetchMixerStatus()
        )
    }
}
