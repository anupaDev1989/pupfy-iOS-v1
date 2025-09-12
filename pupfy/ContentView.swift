//
//  ContentView.swift
//  pupfy
//
//  Created by Anupa De Silva on 9/9/25.
//

import SwiftUI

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
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Color.black.opacity(0.25), in: Circle())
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

                // Fallback toast under the top bar
                if let msg = camera.fallbackMessage {
                    Text(msg)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .transition(.opacity)
                        .padding(.top, 8)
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
                                borderColor: lens == .front ? Color.purple : nil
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
                    countdownRemaining: camera.countdownRemaining,
                    userSoundIds: camera.userSoundIds,
                    selectedSlot: camera.selectedUserSoundSlot,
                    onRandom: { camera.playRandomSound() },
                    onUser1: { camera.playUserSound(slot: 0) },
                    onUser2: { camera.playUserSound(slot: 1) },
                    onUser3: { camera.playUserSound(slot: 2) },
                    onCapture: { camera.capturePhoto() }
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
                        ForEach(1...5, id: \.self) { s in
                            Text("\(s) seconds").tag(s)
                        }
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
    let countdownRemaining: Int
    let userSoundIds: [String]
    let selectedSlot: Int?
    let onRandom: () -> Void
    let onUser1: () -> Void
    let onUser2: () -> Void
    let onUser3: () -> Void
    let onCapture: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            // Left: 2x2 grid of sounds (Random + 3 user-configurable)
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    RoundIconButton(system: "shuffle", isActive: isCountingDown && selectedSlot == nil, action: onRandom)
                    RoundImageButton(image: SoundLibrary.image(for: userSoundIds.indices.contains(0) ? userSoundIds[0] : "cat1"), isActive: isCountingDown && selectedSlot == 0, action: onUser1)
                }
                HStack(spacing: 10) {
                    RoundImageButton(image: SoundLibrary.image(for: userSoundIds.indices.contains(1) ? userSoundIds[1] : "cat1"), isActive: isCountingDown && selectedSlot == 1, action: onUser2)
                    RoundImageButton(image: SoundLibrary.image(for: userSoundIds.indices.contains(2) ? userSoundIds[2] : "cat1"), isActive: isCountingDown && selectedSlot == 2, action: onUser3)
                }
            }
            .frame(width: 120, alignment: .leading)

            Spacer(minLength: 8)

            // Center: Capture button (large)
            Button(action: onCapture) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(isReady ? 0.2 : 0.1))
                        .frame(width: 74, height: 74)
                    Circle()
                        .fill(Color.white.opacity(isReady ? 1.0 : 0.7))
                        .frame(width: 64, height: 64)
                    Image(systemName: "pawprint.fill")
                        .font(.title)
                        .foregroundColor(Color(.systemGray3))
                }
            }
            .disabled(!isReady)
            .accessibilityLabel("Capture")

            Spacer(minLength: 8)

            // Right: Timer
            VStack(spacing: 6) {
                Text("Timer")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.8))
                Text(isCountingDown ? "\(countdownRemaining)s" : "—")
                    .font(.headline.weight(.semibold))
                    .foregroundColor(.white)
                    .frame(minWidth: 44)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.18), in: Capsule())
            }
            .frame(width: 120, alignment: .trailing)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
