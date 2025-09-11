//
//  ContentView.swift
//  pupfy
//
//  Created by Anupa De Silva on 9/9/25.
//

import SwiftUI
 

struct ContentView: View {
    @StateObject private var camera = CameraViewModel()

    var body: some View {
        ZStack {
            // Live camera preview
            // Guide: Touch‑to‑Focus workflow steps 1-2 (tap recognizer + point conversion via preview layer)
            CameraPreview(session: camera.session) { devicePoint, normalized in
                camera.handleTap(devicePoint: devicePoint, normalizedViewPoint: normalized)
            }
                .ignoresSafeArea()

            // Bottom controls overlay
            VStack {
                // Top toast for fallbacks (Guide: UI/UX Tips)
                if let msg = camera.fallbackMessage {
                    Text(msg)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 12)
                        .transition(.opacity)
                }

                Spacer()

                // Lens selection row (Guide: Capability Discovery -> UI gating by availability)
                HStack(spacing: 10) {
                    LensButton(
                        title: "UW",
                        enabled: camera.lensAvailability.ultraWideBack,
                        isActive: camera.activeLens == .ultraWideBack
                    ) { camera.switchTo(lens: .ultraWideBack) }

                    LensButton(
                        title: "Wide",
                        enabled: camera.lensAvailability.wideBack,
                        isActive: camera.activeLens == .wideBack
                    ) { camera.switchTo(lens: .wideBack) }

                    LensButton(
                        title: "Tele",
                        enabled: camera.lensAvailability.telephotoBack,
                        isActive: camera.activeLens == .telephotoBack
                    ) { camera.switchTo(lens: .telephotoBack) }

                    LensButton(
                        title: "Front",
                        enabled: camera.lensAvailability.front,
                        isActive: camera.activeLens == .front
                    ) { camera.switchTo(lens: .front) }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)

                Spacer()
                VStack(spacing: 12) {
                    HStack {
                        Text("Delay")
                            .font(.headline)
                        Spacer()
                        Picker("Delay", selection: $camera.soundDelaySeconds) {
                            ForEach(1...5, id: \.self) { s in
                                Text("\(s)s").tag(s)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 260)
                    }

                    HStack(spacing: 16) {
                        // Front/Back toggle (Guide: Switching Front/Back pattern)
                        Button(action: { camera.toggleFrontBack() }) {
                            Image(systemName: "arrow.triangle.2.circlepath.camera")
                                .font(.title2)
                                .padding(10)
                                .background(Color.white.opacity(0.2))
                                .foregroundColor(.white)
                                .clipShape(Circle())
                        }

                        Button(action: { camera.playDelayedSound() }) {
                            HStack(spacing: 8) {
                                Image(systemName: camera.isPlayingCountdown ? "hourglass" : "speaker.wave.2.fill")
                                Text(camera.isPlayingCountdown ? "Waiting…" : "Sound")
                                    .fontWeight(.semibold)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.2))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                        }
                        .disabled(camera.isPlayingCountdown)

                        Button(action: { camera.capturePhoto() }) {
                            ZStack {
                                Circle()
                                    .fill(Color.white.opacity((!camera.isSessionRunning || camera.isSwitchingDevice) ? 0.1 : 0.2))
                                    .frame(width: 64, height: 64)
                                Circle()
                                    .fill(Color.white.opacity((!camera.isSessionRunning || camera.isSwitchingDevice) ? 0.7 : 1.0))
                                    .frame(width: 54, height: 54)
                                Image(systemName: "pawprint.fill")
                                    .font(.title)
                                    .foregroundColor(Color(.systemGray3))
                            }
                        }
                        .accessibilityLabel("Capture")
                        .disabled(!camera.isSessionRunning || camera.isSwitchingDevice)
                    }
                }
                .padding()
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal)
                .padding(.bottom, 24)
            }

            // Focus reticle overlay at tapped point (Guide: Touch‑to‑Focus step 4)
            GeometryReader { geo in
                if let p = camera.lastTapNormalizedPoint {
                    let x = max(0, min(1, p.x)) * geo.size.width
                    let y = max(0, min(1, p.y)) * geo.size.height
                    Circle()
                        .strokeBorder(Color.yellow, lineWidth: 2)
                        .frame(width: 80, height: 80)
                        .position(x: x, y: y)
                        .shadow(color: Color.black.opacity(0.4), radius: 6)
                        .transition(.opacity)
                        .animation(.easeOut(duration: 0.2), value: camera.lastTapNormalizedPoint)
                }
            }
        }
        .onAppear { camera.startSession() }
        .onDisappear { camera.stopSession() }
    }
}

private struct LensButton: View {
    let title: String
    let enabled: Bool
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline).bold()
                .frame(minWidth: 44)
                .padding(.vertical, 8)
                .padding(.horizontal, 10)
                .background(isActive ? Color.white.opacity(0.9) : Color.white.opacity(0.2))
                .foregroundColor(isActive ? .black : .white)
                .clipShape(Capsule())
        }
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.4)
        .overlay(
            Group {
                if !enabled {
                    Capsule().stroke(Color.white.opacity(0.2))
                }
            }
        )
        .accessibilityLabel("Switch to \(title) lens")
    }
}

 
