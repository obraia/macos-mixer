import Foundation

enum AppContainer {
    static let systemAudioRepository: SystemAudioRepository = ProcessTapAudioRepository()

    static let getSystemAudioStateUseCase = GetSystemAudioStateUseCase(repository: systemAudioRepository)
    static let updateSystemAudioUseCase = UpdateSystemAudioUseCase(repository: systemAudioRepository)
}
