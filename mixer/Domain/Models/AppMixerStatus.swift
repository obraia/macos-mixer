struct AppMixerStatus: Equatable {
    enum Issue: Equatable {
        /// Taps are running but only silence arrives, which is what macOS does without permission.
        case noAudioCaptured
        case failed(String)
    }

    let activeTapCount: Int
    let issue: Issue?
}
