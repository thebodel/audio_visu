//
//  ContentView.swift
//  widget
//
//  Created by Bohdan on 29/03/2026.
//

import SwiftUI

struct ContentView: View {
    @StateObject private var audioCapture = AppAudioCapture()

    var body: some View {
        ZStack {

            HStack(spacing: 2)  {
                ForEach(audioCapture.currentBands.indices, id: \.self) { index in
                    let band = audioCapture.currentBands[index]
                    let extra = band > 0.02 ? CGFloat.random(in: 0...8) : 0

                    Rectangle()
                        .frame(width: 4, height: max(4, CGFloat(band * 20) + extra))
                        .cornerRadius(2)
                        .animation(.linear(duration: 0.4), value: audioCapture.currentBands)
                }
            }
        }
        .task {
            do {
                try await audioCapture.startCapturing(appName: "Music")
            } catch {
                print("Ошибка запуска захвата:", error)
            }
        }
        .onDisappear {
            Task {
                try? await audioCapture.stopCapturing()
            }
        }
    }
}

#Preview {
    ContentView()
}
