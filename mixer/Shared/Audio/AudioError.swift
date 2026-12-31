import Foundation

nonisolated enum AudioError: LocalizedError {
    case propertyUnavailable
    case osStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .propertyUnavailable:
            return String(localized: "This audio property is not available on this device.")
        case .osStatus(let status):
            return String(localized: "Core Audio error: \(status).")
        }
    }
}
