import CoreAudio

protocol SystemAudioRepository {
    func fetchSystemVolume() throws -> Float
    func setSystemVolume(_ value: Float) throws

    func fetchOutputDevices() throws -> [AudioDevice]
    func setDefaultOutputDevice(_ deviceID: AudioObjectID) throws

    func fetchRunningAppSessions() -> [AppAudioSession]
    func setAppVolume(bundleIdentifier: String, volume: Float)
    func fetchMixerStatus() -> AppMixerStatus
}
