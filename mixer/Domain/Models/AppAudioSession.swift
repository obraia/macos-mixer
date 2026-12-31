import Foundation

struct AppAudioSession: Identifiable, Hashable {
    var id: String { bundleIdentifier ?? processIdentifier.description }

    let bundleIdentifier: String?
    let displayName: String
    let processIdentifier: pid_t
    var volume: Float
    let isMuted: Bool
    var isControllable: Bool
}
