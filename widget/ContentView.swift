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
            LinearGradient(
                colors: [
                    Color(red: 0.09, green: 0.10, blue: 0.12),
                    Color(red: 0.15, green: 0.07, blue: 0.08),
                    Color(red: 0.05, green: 0.08, blue: 0.10)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            HStack(alignment: .bottom, spacing: 8) {
                ForEach(audioCapture.currentBands.indices, id: \.self) { index in
                    let band = audioCapture.currentBands[index]

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.red.opacity(0.95),
                                    Color.white.opacity(0.9)
                                ],
                                startPoint: .bottom,
                                endPoint: .top
                            )
                        )
                        .frame(width: 14, height: max(12, CGFloat(band * 90) + 12))
                        .animation(.linear(duration: 0.08), value: audioCapture.currentBands)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            }
            .shadow(color: Color.black.opacity(0.22), radius: 24, y: 12)
            .padding(28)
        }
        .frame(minWidth: 320, minHeight: 220)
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
