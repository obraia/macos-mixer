//
//  mixerApp.swift
//  mixer
//
//  Created by Bryan Diniz on 12/04/26.
//

import SwiftUI

@main
struct mixerApp: App {
    // Lives with the app, not the panel, so volumes stay applied while the panel is closed.
    @StateObject private var viewModel = MixerViewModel(
        getStateUseCase: AppContainer.getSystemAudioStateUseCase,
        updateStateUseCase: AppContainer.updateSystemAudioUseCase
    )

    var body: some Scene {
        MenuBarExtra {
            ContentView(viewModel: viewModel)
        } label: {
            Image(nsImage: MenuBarIcon.image)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(viewModel: viewModel)
        }
    }
}
