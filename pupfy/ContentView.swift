//
//  ContentView.swift
//  pupfy
//
//  Created by Anupa De Silva on 9/9/25.
//

import SwiftUI
import AVFoundation
import UIKit

struct ContentView: View {
    @StateObject private var camera = CameraViewModel()
    @State private var showSettings = false

    var body: some View {
        ZStack {
            // Live camera preview
            CameraPreview(session: camera.session) { devicePoint, normalized in
                camera.handleTap(devicePoint: devicePoint, normalizedViewPoint: normalized)
            }
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Top overlays
                HStack {
                    // Flash toggle (top-left)
                    Button(action: { camera.toggleFlash() }) {
                        Image(systemName: camera.flashEnabled ? "bolt.fill" : "bolt.slash")
                            .font(.title3.weight(.bold))
                            .foregroundColor(camera.flashEnabled ? PupfyColors.accent : .white)
                            .padding(10)
                            .background(Color.black.opacity(camera.flashEnabled ? 0.9 : 0.25), in: Circle())
                    }
                    .disabled(!camera.activeLens.isBack)

                    Spacer()

                    // Settings (top-right)
                    Button(action: { showSettings = true }) {
                        Image(systemName: "line.3.horizontal")
                            .font(.title3.weight(.bold))
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Color.black.opacity(0.25), in: Circle())
                    }
                    .sheet(isPresented: $showSettings) {
                        SettingsView(camera: camera)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)

                // Countdown chip (appears before Playing Sound chip)
                if camera.showCountdownChip {
                    Text("\(camera.countdownRemaining)s")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .transition(.opacity)
                        .padding(.top, 8)
                }
                
                // Fallback toast under the top bar
                if let msg = camera.fallbackMessage {
                    Text(msg)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .transition(.opacity)
                        .padding(.top, camera.showCountdownChip ? 4 : 8)
                }

                Spacer()

                // Sound selector row
                HorizontalSoundSelector(selectedSoundId: $camera.selectedSoundId)
                    .environmentObject(camera)
                    .padding(.bottom, 12)

                // Bottom Control Dock
                BottomTray(
                    isReady: camera.isSessionRunning && !camera.isSwitchingDevice,
                    onCapture: { camera.capturePhoto() },
                    onPhotos: { openPhotosApp() }
                )
                .padding()
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal)
                .padding(.bottom, 22)
            }

            // Vertical Lens Selector (as an overlay)
            HStack {
                Spacer()
                LensVerticalList(camera: camera, availableLenses: availableLenses)
            }
            .padding(.trailing, 8)
            
            // (Removed) Lens vertical selector overlay — replaced by horizontal list

            // Focus reticle overlay at tapped point
            GeometryReader { geo in
                if let p = camera.lastTapNormalizedPoint {
                    let x = max(0, min(1, p.x)) * geo.size.width
                    let y = max(0, min(1, p.y)) * geo.size.height
                    Circle()
                        .strokeBorder(PupfyColors.accent, lineWidth: 2)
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
    
    // Function to open Photos app
    private func openPhotosApp() {
        if let url = URL(string: "photos-redirect://") {
            UIApplication.shared.open(url)
        }
    }

    // Available lenses derived from capability discovery
    private var availableLenses: [LensKind] {
        var arr: [LensKind] = []
        if camera.lensAvailability.ultraWideBack { arr.append(.ultraWideBack) }
        if camera.lensAvailability.wideBack { arr.append(.wideBack) }
        if camera.lensAvailability.telephotoBack { arr.append(.telephotoBack) }
        if camera.lensAvailability.front { arr.append(.front) }
        return arr
    }

    // Labels for lens chips
    private func lensChipLabel(for lens: LensKind) -> String {
        switch lens {
        case .front: return "Front"
        case .ultraWideBack: return "0.5x"
        case .wideBack: return "1x"
        case .telephotoBack: return "5x"
        }
    }
}

// MARK: - Components

private struct LensChip: View {
    let title: String
    let isActive: Bool
    var borderColor: Color? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(isActive ? Color.white.opacity(0.95) : Color.white.opacity(0.22))
                .foregroundColor(isActive ? .black : .white)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(borderColor ?? Color.clear, lineWidth: borderColor == nil ? 0 : 2)
                )
        }
    }
}


// Lightweight settings sheet
private struct SettingsView: View {
    @ObservedObject var camera: CameraViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var testSoundId: String = SoundLibrary.defaultIds.first ?? (SoundLibrary.all.first?.id ?? "cat1")

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Countdown")) {
                    Picker("Delay", selection: $camera.soundDelaySeconds) {
                        Text("No Delay").tag(0)
                        Text("1s").tag(1)
                        Text("2s").tag(2)
                        Text("3s").tag(3)
                    }
                    .pickerStyle(.segmented)
                }

                Section(header: Text("Camera")) {
                    HStack {
                        Text("Active Lens")
                        Spacer()
                        Text(camera.activeLens.isBack ? "Back" : "Front")
                            .foregroundColor(.secondary)
                    }
                }

                Section(header: Text("Photo Quality")) {
                    Picker("Quality", selection: $camera.photoQualityPreference) {
                        Text("Speed").tag(AVCapturePhotoOutput.QualityPrioritization.speed)
                        Text("Balanced").tag(AVCapturePhotoOutput.QualityPrioritization.balanced)
                        Text("Quality").tag(AVCapturePhotoOutput.QualityPrioritization.quality)
                    }
                    .pickerStyle(.segmented)
                }

                Section(header: Text("Sound Test"), footer: Text("Use to verify audio pipeline without countdown.")) {
                    Picker("Sound", selection: $testSoundId) {
                        ForEach(SoundLibrary.all, id: \.id) { item in
                            Text(item.displayName).tag(item.id)
                        }
                    }
                    Button("Play Now") {
                        camera.playNow(id: testSoundId)
                    }
                    Button("Speak Test") {
                        camera.speakTest()
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct BottomTray: View {
    let isReady: Bool
    let onCapture: () -> Void
    let onPhotos: () -> Void

    var body: some View {
        ZStack {
            // Center: Capture button (large), increased ~30%
            Button(action: onCapture) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(isReady ? 0.2 : 0.1))
                        .frame(width: 104, height: 104)
                    Circle()
                        .fill(Color.white.opacity(isReady ? 1.0 : 0.7))
                        .frame(width: 91, height: 91)
                    Image(systemName: "pawprint.fill")
                        .font(.title)
                        .foregroundColor(PupfyColors.primary)
                }
            }
            .disabled(!isReady)
            .accessibilityLabel("Capture")
        }
        .frame(maxWidth: .infinity)
        .overlay(
            HStack {
                Spacer()
                // Right: Photos button (unchanged)
                Button(action: onPhotos) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.title2)
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.2))
                        .clipShape(Circle())
                }
                .accessibilityLabel("Open Photos")
            }
        )
    }
}


// (Removed legacy LensVerticalList)

// MARK: - Horizontal Sound Selector
private struct HorizontalSoundSelector: View {
    @Binding var selectedSoundId: String
    @EnvironmentObject var camera: CameraViewModel

    var body: some View {
        HStack(spacing: 12) {
            // Fixed Random sound button (left) aligned with other sound buttons
            VStack(spacing: 4) {
                // Hidden label placeholder to keep vertical alignment consistent
                Text("Random")
                    .font(.caption2)
                    .foregroundColor(.white)
                    .padding(.vertical, 2)
                    .padding(.horizontal, 6)
                    .background(Color.black.opacity(0.5))
                    .clipShape(Capsule())
                    .opacity(0)

                Button(action: { camera.playRandomSound() }) {
                    Image(systemName: "shuffle")
                        .font(.title3)
                        .foregroundColor(.white)
                        .frame(width: 50, height: 50)
                        .background(Color.white.opacity(0.2))
                        .clipShape(Circle())
                }
                .accessibilityLabel("Play Random Sound")
            }

            // Scrollable sounds list (right)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(SoundLibrary.all, id: \.id) { sound in
                        VStack(spacing: 4) {
                            // Selected sound name overlay
                            Text(sound.displayName)
                                .font(.caption2)
                                .foregroundColor(.white)
                                .padding(.vertical, 2)
                                .padding(.horizontal, 6)
                                .background(Color.black.opacity(0.5))
                                .clipShape(Capsule())
                                .opacity(selectedSoundId == sound.id ? 1 : 0)

                            // Icon Button
                            SoundIconButton(sound: sound, isSelected: selectedSoundId == sound.id) {
                                selectedSoundId = sound.id
                                camera.playNow(id: sound.id)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 70) // Height accommodates text overlays above icons
    }
}

private struct SoundIconButton: View {
    let sound: SoundItem
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SoundLibrary.image(for: sound.id)
                .resizable()
                .scaledToFit()
                .frame(width: 28, height: 28)
                .foregroundColor(.white)
                .frame(width: 50, height: 50)
                .background(isSelected ? Color.white.opacity(0.35) : Color.white.opacity(0.2))
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(isSelected ? 0.9 : 0), lineWidth: 2)
                )
        }
    }
}

private struct LensVerticalList: View {
    @ObservedObject var camera: CameraViewModel
    let availableLenses: [LensKind]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(availableLenses, id: \.rawValue) { lens in
                LensChip(
                    title: lensChipLabel(for: lens),
                    isActive: camera.activeLens == lens,
                    borderColor: lens == .front ? PupfyColors.secondaryAccent : nil
                ) {
                    camera.switchTo(lens: lens)
                }
            }
        }
    }
    
    private func lensChipLabel(for lens: LensKind) -> String {
        switch lens {
        case .front: return "Front"
        case .ultraWideBack: return "0.5x"
        case .wideBack: return "1x"
        case .telephotoBack: return "5x"
        }
    }
}

