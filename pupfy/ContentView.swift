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
                .padding(.horizontal, 16)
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

                // Lens selection row (centered)
                HStack {
                    Spacer()
                    HStack(spacing: 8) {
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
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)

                // Removed legacy zoom steps row (now covered by lens selector)

                // Bottom tray
                BottomTray(
                    isReady: camera.isSessionRunning && !camera.isSwitchingDevice,
                    isCountingDown: camera.isPlayingCountdown,
                    userSoundIds: camera.userSoundIds,
                    selectedSlot: camera.selectedUserSoundSlot,
                    onRandom: { camera.playRandomSound() },
                    onUser1: { camera.playUserSound(slot: 0) },
                    onUser2: { camera.playUserSound(slot: 1) },
                    onUser3: { camera.playUserSound(slot: 2) },
                    onCapture: { camera.capturePhoto() },
                    onPhotos: { openPhotosApp() }
                )
                .padding(.horizontal)
                .padding(.bottom, 22)
            }
            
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

private struct RoundImageButton: View {
    let image: Image
    var isActive: Bool = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            image
                .resizable()
                .scaledToFit()
                .frame(width: 22, height: 22)
                .foregroundColor(.white)
                .frame(width: 44, height: 44)
                .background((isActive ? Color.white.opacity(0.35) : Color.white.opacity(0.2)))
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(isActive ? 0.9 : 0), lineWidth: 2)
                )
                .clipShape(Circle())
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
    let isCountingDown: Bool
    let userSoundIds: [String]
    let selectedSlot: Int?
    let onRandom: () -> Void
    let onUser1: () -> Void
    let onUser2: () -> Void
    let onUser3: () -> Void
    let onCapture: () -> Void
    let onPhotos: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            // Left: Random button (pinned) + vertical paging list of user sounds
            HStack(spacing: 12) {
                // Random is always visible
                RoundIconButton(system: "shuffle", isActive: isCountingDown && selectedSlot == nil, action: onRandom)

                // Vertically paged list of user sound buttons (one full button visible at a time)
                VerticalSoundList(
                    ids: userSoundIds,
                    isCountingDown: isCountingDown,
                    selectedSlot: selectedSlot,
                    onTapIndex: { idx in
                        switch idx {
                        case 0: onUser1()
                        case 1: onUser2()
                        default: onUser3()
                        }
                    }
                )
            }
            .frame(width: 120, alignment: .leading)

            Spacer(minLength: 8)

            // Center: Capture button (large)
            Button(action: onCapture) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(isReady ? 0.2 : 0.1))
                        .frame(width: 80, height: 80)
                    Circle()
                        .fill(Color.white.opacity(isReady ? 1.0 : 0.7))
                        .frame(width: 70, height: 70)
                    Image(systemName: "pawprint.fill")
                        .font(.title)
                        .foregroundColor(PupfyColors.primary)
                }
            }
            .disabled(!isReady)
            .accessibilityLabel("Capture")

            Spacer(minLength: 8)

            // Right: Photos button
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
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        // Clip content to the same rounded rectangle so the sound list disappears at the dock edges
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct RoundIconButton: View {
    let system: String
    var isActive: Bool = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.title3)
                .foregroundColor(.white)
                .frame(width: 44, height: 44)
                .background((isActive ? Color.white.opacity(0.35) : Color.white.opacity(0.2)))
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(isActive ? 0.9 : 0), lineWidth: 2)
                )
                .clipShape(Circle())
        }
    }
}

// (Removed legacy LensVerticalList)

// MARK: - Vertical sound list (paged)
private struct VerticalSoundList: View {
    let ids: [String]
    let isCountingDown: Bool
    let selectedSlot: Int?
    let onTapIndex: (Int) -> Void

    @State private var index: Int = 0

    var body: some View {
        // Fixed-size vertical pager (one button visible), navigated by an up/down drag.
        let buttonSize: CGFloat = 44
        let safeIndex = min(max(index, 0), max(ids.count - 1, 0))
        RoundImageButton(
            image: SoundLibrary.image(for: ids.indices.contains(safeIndex) ? ids[safeIndex] : "cat1"),
            isActive: isCountingDown && selectedSlot == safeIndex,
            action: { onTapIndex(safeIndex) }
        )
        .frame(width: buttonSize, height: buttonSize)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 10)
                .onEnded { value in
                    let dy = value.translation.height
                    if dy < -16 { index = min(index + 1, max(ids.count - 1, 0)) }
                    else if dy > 16 { index = max(index - 1, 0) }
                }
        )
        .accessibilityLabel("Sound selector")
        .accessibilityValue(ids.indices.contains(safeIndex) ? ids[safeIndex] : "")
    }
}
