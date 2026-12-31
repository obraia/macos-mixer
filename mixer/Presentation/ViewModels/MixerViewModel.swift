import Combine
import CoreAudio
import Foundation
import AppKit

@MainActor
final class MixerViewModel: ObservableObject {
    @Published var systemVolume: Float = 0
    @Published var isSystemVolumeControllable = true
    @Published var outputDevices: [AudioDevice] = []
    @Published var selectedOutputDeviceID: AudioObjectID?
    @Published var appSessions: [AppAudioSession] = []
    @Published var warningMessage: String?
    @Published var mixerStatus = ""
    @Published var needsAudioCapturePermission = false
    @Published var rememberRecentlyActiveApps = true {
        didSet {
            UserDefaults.standard.set(
                rememberRecentlyActiveApps,
                forKey: Preferences.rememberRecentlyActiveAppsKey
            )

            if !rememberRecentlyActiveApps {
                rememberedAppSessions.removeAll()
            }

            guard oldValue != rememberRecentlyActiveApps else {
                return
            }

            refresh()
        }
    }

    private let getStateUseCase: GetSystemAudioStateUseCase
    private let updateStateUseCase: UpdateSystemAudioUseCase
    private var refreshTimer: Timer?
    private var localAppVolumes: [String: Float] = [:]
    private var rememberedAppSessions: [String: AppAudioSession] = [:]
    private var isRefreshingState = false
    private var refreshRequestedWhileRunning = false

    private enum Preferences {
        static let rememberRecentlyActiveAppsKey = "mixer.preferences.rememberRecentlyActiveApps"
    }

    init(
        getStateUseCase: GetSystemAudioStateUseCase,
        updateStateUseCase: UpdateSystemAudioUseCase
    ) {
        self.getStateUseCase = getStateUseCase
        self.updateStateUseCase = updateStateUseCase

        if UserDefaults.standard.object(forKey: Preferences.rememberRecentlyActiveAppsKey) != nil {
            rememberRecentlyActiveApps = UserDefaults.standard.bool(forKey: Preferences.rememberRecentlyActiveAppsKey)
        }

        refresh()
        startAutoRefresh()
    }

    deinit {
        refreshTimer?.invalidate()
    }

    func refresh() {
        guard !isRefreshingState else {
            refreshRequestedWhileRunning = true
            return
        }

        isRefreshingState = true
        let useCase = getStateUseCase

        Task { [weak self] in
            guard let self else {
                return
            }

            let result: Result<MixerState, Error> = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: Result { try useCase.execute() })
                }
            }

            self.applyRefreshResult(result)
        }
    }

    func setSystemVolume(_ value: Float) {
        guard isSystemVolumeControllable else {
            warningMessage = Self.fixedVolumeMessage
            return
        }

        do {
            try updateStateUseCase.setSystemVolume(value)
            systemVolume = min(max(value, 0), 1)
            warningMessage = nil
        } catch {
            warningMessage = error.localizedDescription
        }
    }

    func selectOutputDevice(_ deviceID: AudioObjectID) {
        do {
            try updateStateUseCase.setDefaultOutputDevice(deviceID)
            refresh()
            warningMessage = nil
        } catch {
            warningMessage = error.localizedDescription
        }
    }

    func setAppVolume(_ value: Float, for session: AppAudioSession) {
        let clamped = min(max(value, 0), 1)
        localAppVolumes[session.id] = clamped

        if let index = appSessions.firstIndex(where: { $0.id == session.id }) {
            appSessions[index].volume = clamped
        }

        guard let bundleIdentifier = session.bundleIdentifier else {
            warningMessage = String(localized: "This app does not provide an identifier.")
            return
        }

        updateStateUseCase.setAppVolume(bundleIdentifier: bundleIdentifier, volume: clamped)
    }

    private func applyRefreshResult(_ result: Result<MixerState, Error>) {
        defer {
            isRefreshingState = false

            if refreshRequestedWhileRunning {
                refreshRequestedWhileRunning = false
                refresh()
            }
        }

        switch result {
        case .success(let state):
            isSystemVolumeControllable = state.systemVolumeAvailable
            if state.systemVolumeAvailable {
                systemVolume = state.systemVolume
            }
            outputDevices = state.outputDevices
            selectedOutputDeviceID = state.outputDevices.first(where: { $0.isDefault })?.id
            applyMixerStatus(state.mixerStatus)

            let activeSessions = state.appSessions.map { session in
                guard let override = localAppVolumes[session.id] else {
                    return session
                }

                var updatedSession = session
                updatedSession.volume = override
                return updatedSession
            }

            if rememberRecentlyActiveApps {
                for session in activeSessions {
                    rememberedAppSessions[session.id] = session
                }

                let openProcessIDs = Set(
                    NSWorkspace.shared.runningApplications
                        .filter { !$0.isTerminated }
                        .map(\.processIdentifier)
                )

                rememberedAppSessions = rememberedAppSessions.filter { _, session in
                    openProcessIDs.contains(session.processIdentifier)
                }

                appSessions = rememberedAppSessions.values
                    .map { session in
                        var updated = session
                        if let override = localAppVolumes[session.id] {
                            updated.volume = override
                        }
                        return updated
                    }
                    .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
            } else {
                rememberedAppSessions.removeAll()
                appSessions = activeSessions
            }
        case .failure(let error):
            warningMessage = error.localizedDescription
        }
    }

    private func applyMixerStatus(_ status: AppMixerStatus) {
        needsAudioCapturePermission = status.issue == .noAudioCaptured
        mixerStatus = status.activeTapCount == 0
            ? String(localized: "No app volumes are lowered. Audio takes the normal system path.")
            : String(localized: "Apps with adjusted volume: \(status.activeTapCount).")

        switch status.issue {
        case .noAudioCaptured:
            warningMessage = String(localized: "macOS is not delivering app audio. Allow Mixer in Screen & System Audio Recording.")
        case .failed(let message):
            warningMessage = message
        case nil:
            warningMessage = isSystemVolumeControllable ? nil : Self.fixedVolumeMessage
        }
    }

    private static let fixedVolumeMessage = String(localized: "The current output has a fixed volume. Adjust it on the device itself.")

    private func startAutoRefresh() {
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else {
                return
            }

            Task { @MainActor in
                self.refresh()
            }
        }
    }

    static func preview() -> MixerViewModel {
        MixerViewModel(
            getStateUseCase: GetSystemAudioStateUseCase(repository: PreviewAudioRepository()),
            updateStateUseCase: UpdateSystemAudioUseCase(repository: PreviewAudioRepository())
        )
    }
}

private final class PreviewAudioRepository: SystemAudioRepository {
    func fetchSystemVolume() throws -> Float { 0.62 }

    func setSystemVolume(_ value: Float) throws {}

    func fetchOutputDevices() throws -> [AudioDevice] {
        [
            AudioDevice(id: 1, name: "Mac mini Speakers", kind: .builtIn, isDefault: true),
            AudioDevice(id: 2, name: "Soundcore Life Q20+", kind: .bluetooth, isDefault: false),
            AudioDevice(id: 3, name: "PG-CFCFS49U", kind: .display, isDefault: false)
        ]
    }

    func setDefaultOutputDevice(_ deviceID: AudioObjectID) throws {}

    func fetchRunningAppSessions() -> [AppAudioSession] {
        [
            AppAudioSession(bundleIdentifier: "com.apple.Music", displayName: "Music", processIdentifier: 101, volume: 0.78, isMuted: false, isControllable: true),
            AppAudioSession(bundleIdentifier: "com.spotify.client", displayName: "Spotify", processIdentifier: 102, volume: 0.42, isMuted: false, isControllable: true),
            AppAudioSession(bundleIdentifier: "com.apple.Safari", displayName: "Safari", processIdentifier: 103, volume: 0.9, isMuted: false, isControllable: true)
        ]
    }

    func setAppVolume(bundleIdentifier: String, volume: Float) {}

    func fetchMixerStatus() -> AppMixerStatus {
        AppMixerStatus(activeTapCount: 2, issue: nil)
    }
}
