import Foundation

nonisolated enum AudioError: LocalizedError {
    case propertyUnavailable
    case osStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .propertyUnavailable:
            return "Propriedade de áudio indisponível neste dispositivo."
        case .osStatus(let status):
            return "Erro do Core Audio: \(status)."
        }
    }
}
