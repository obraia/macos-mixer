import CoreAudio

struct AudioDevice: Identifiable, Hashable {
    enum Kind {
        case builtIn, bluetooth, display, airPlay, virtual, other
    }

    let id: AudioObjectID
    let name: String
    let kind: Kind
    let isDefault: Bool
}
