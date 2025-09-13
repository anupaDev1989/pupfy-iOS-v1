//
//  CameraViewModel.swift
//  pupfy
//
//  Created by Cascade on 9/9/25.
//

import Foundation
import CoreGraphics
import AVFoundation
import Photos
import AudioToolbox
#if canImport(UIKit)
import UIKit
#endif
// Import AVFAudio (AVAudioSession/AVAudioPlayer) only for iOS to avoid macOS availability errors
#if os(iOS)
import AVFAudio
#endif
// Local sound registry
// NOTE: This file is part of the main target; we can reference SoundLibrary defined in SoundLibrary.swift

// MARK: - Lens Types & Resolver (Guide: Capability Discovery / Fallbacks)
// Inlined here to ensure availability to the compiler even if Xcode target membership
// hasn't refreshed for newly added files yet.
enum LensKind: String, CaseIterable, Codable {
    case ultraWideBack
    case wideBack
    case telephotoBack
    case front

    var isBack: Bool {
        switch self {
        case .ultraWideBack, .wideBack, .telephotoBack: return true
        case .front: return false
        }
    }
}

struct LensAvailability: Equatable {
    let ultraWideBack: Bool
    let wideBack: Bool
    let telephotoBack: Bool
    let front: Bool

    var anyBack: Bool { ultraWideBack || wideBack || telephotoBack }
}

final class LensResolver {
    func discoverAvailability() -> LensAvailability {
        #if os(iOS)
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInUltraWideCamera,
            .builtInWideAngleCamera,
            .builtInTelephotoCamera,
            .builtInTrueDepthCamera
        ]
        let back = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .back)
        let front = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .front)
        let backTypes = Set(back.devices.map { $0.deviceType })
        let frontTypes = Set(front.devices.map { $0.deviceType })
        return LensAvailability(
            ultraWideBack: backTypes.contains(.builtInUltraWideCamera),
            wideBack: backTypes.contains(.builtInWideAngleCamera),
            telephotoBack: backTypes.contains(.builtInTelephotoCamera),
            front: frontTypes.contains(.builtInTrueDepthCamera) || frontTypes.contains(.builtInWideAngleCamera)
        )
        #else
        return LensAvailability(ultraWideBack: false, wideBack: true, telephotoBack: false, front: true)
        #endif
    }

    func resolveBestDevice(for requested: LensKind) -> (device: AVCaptureDevice, resolved: LensKind)? {
        #if os(iOS)
        switch requested {
        case .ultraWideBack:
            if let d = device(for: .builtInUltraWideCamera, position: .back) { return (d, .ultraWideBack) }
            if let d = device(for: .builtInWideAngleCamera, position: .back) { return (d, .wideBack) }
            return nil
        case .wideBack:
            if let d = device(for: .builtInWideAngleCamera, position: .back) { return (d, .wideBack) }
            if let d = device(for: .builtInUltraWideCamera, position: .back) { return (d, .ultraWideBack) }
            if let d = device(for: .builtInTelephotoCamera, position: .back) { return (d, .telephotoBack) }
            return nil
        case .telephotoBack:
            if let d = device(for: .builtInTelephotoCamera, position: .back) { return (d, .telephotoBack) }
            if let d = device(for: .builtInWideAngleCamera, position: .back) { return (d, .wideBack) }
            return nil
        case .front:
            if let d = device(for: .builtInTrueDepthCamera, position: .front) { return (d, .front) }
            if let d = device(for: .builtInWideAngleCamera, position: .front) { return (d, .front) }
            return nil
        }
        #else
        return nil
        #endif
    }

    private func device(for deviceType: AVCaptureDevice.DeviceType, position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let session = AVCaptureDevice.DiscoverySession(deviceTypes: [deviceType], mediaType: .video, position: position)
        return session.devices.first
    }
}

final class CameraViewModel: NSObject, ObservableObject {
    // MARK: - Session
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "camera.session.queue")
    private var videoDeviceInput: AVCaptureDeviceInput?
    private let photoOutput = AVCapturePhotoOutput()
    private var isSessionConfigured = false

    // MARK: - State
    @Published var isSessionRunning = false
    @Published var soundDelaySeconds: Int = 1
    @Published var isPlayingCountdown = false
    @Published var countdownRemaining: Int = 0
    @Published var showCountdownChip: Bool = false
    private var countdownTimer: DispatchSourceTimer?
    @Published var cameraAuthorized = false
    @Published var permissionDenied = false

    // Flash & Zoom
    @Published var flashEnabled: Bool = false
    @Published var zoomFactor: CGFloat = 1.0
    @Published var availableZoomFactors: [CGFloat] = [0.5, 1.0, 5.0]
    private var pendingZoomFactor: CGFloat?

    // MARK: - Lens & Focus (Guide: Capability Discovery / Switching / Touch-to-Focus)
    private let lensResolver = LensResolver()
    @Published var lensAvailability: LensAvailability = .init(ultraWideBack: false, wideBack: false, telephotoBack: false, front: false)
    @Published var activeLens: LensKind = .wideBack
    private var lastBackLens: LensKind = .wideBack
    private var subjectAreaObserver: NSObjectProtocol?
    @Published var fallbackMessage: String? // transient UI message when fallbacks occur
    @Published var isSwitchingDevice: Bool = false
    @Published var isCapturing: Bool = false

    // Reticle position in normalized view space (0..1). Set on tap; UI may animate/fade this.
    @Published var lastTapNormalizedPoint: CGPoint?

    var isUsingBackCamera: Bool { activeLens.isBack }

    private let defaultsKeyActiveLens = "camera.activeLens"
    private let defaultsKeyLastBackLens = "camera.lastBackLens"

    // MARK: - Audio
    private var audioPlayer: AVAudioPlayer?
    private var avPlayer: AVPlayer?
    private var avQueuePlayer: AVQueuePlayer?
    @Published var userSoundIds: [String] = SoundLibrary.defaultIds
    private let defaultsKeyUserSounds = "sound.user.ids"
    @Published var selectedUserSoundSlot: Int? = nil // highlights pressed button during countdown

    override init() {
        super.init()
        if let restored = restoredUserSoundIds() {
            let valid = restored.filter { SoundLibrary.item(for: $0) != nil }
            userSoundIds = valid.isEmpty ? SoundLibrary.defaultIds : valid
        } else {
            userSoundIds = SoundLibrary.defaultIds
        }
    }
}

// MARK: - Public API
extension CameraViewModel {
    func startSession() {
        // Ensure permissions first
        checkCameraAuthorization { [weak self] authorized in
            guard let self else { return }
            self.cameraAuthorized = authorized
            if !authorized {
                DispatchQueue.main.async { self.permissionDenied = true }
                return
            }
            self.requestPhotoLibraryAccessIfNeeded()
            self.configureAudioSession()
            self.debugListBundleMP3s()
            SoundPool.shared.warm()

            // Discover capabilities early to gate UI (Guide: Capability Discovery)
            let availability = self.lensResolver.discoverAvailability()
            DispatchQueue.main.async { self.lensAvailability = availability }

            self.sessionQueue.async {
                if !self.isSessionConfigured {
                    self.configureSession()
                }
                guard !self.session.isRunning else { return }
                self.session.startRunning()
                DispatchQueue.main.async { self.isSessionRunning = true }
            }
        }
    }

    func stopSession() {
        sessionQueue.async {
            guard self.session.isRunning else { return }
            self.unobserveSubjectAreaChanges()
            self.session.stopRunning()
            DispatchQueue.main.async { self.isSessionRunning = false }
        }
    }

    func capturePhoto() {
        lightHaptic()
        sessionQueue.async {
            // Preflight readiness checks to avoid crashes when no active connection
            guard self.isSessionConfigured, self.session.isRunning, self.videoDeviceInput != nil, self.isSwitchingDevice == false, self.isCapturing == false else {
                DispatchQueue.main.async { self.fallbackMessage = "Camera not ready" }
                return
            }
            let hasActiveConnection = self.photoOutput.connections.contains { $0.isEnabled && $0.isActive }
            guard hasActiveConnection else {
                DispatchQueue.main.async { self.fallbackMessage = "Camera connection not active" }
                return
            }
            print("[Camera] capturePhoto: starting capture")
            DispatchQueue.main.async { self.isCapturing = true }
            let settings = AVCapturePhotoSettings()
            // Clamp quality prioritization to output capability to prevent crash
            let maxPQ = self.photoOutput.maxPhotoQualityPrioritization
            switch maxPQ {
            case .quality:
                settings.photoQualityPrioritization = .quality
            case .balanced:
                settings.photoQualityPrioritization = .balanced
            default:
                settings.photoQualityPrioritization = .speed
            }
            // Apply flash if supported and using a back camera with hardware flash
            #if os(iOS)
            if let device = self.videoDeviceInput?.device, device.hasFlash, self.activeLens.isBack {
                settings.flashMode = self.flashEnabled ? .on : .off
            }
            #endif
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    func playDelayedSound() { playDelayedSound(id: nil) }

    func playDelayedSound(id: String?, restart: Bool = false) {
        if isPlayingCountdown && !restart { return }
        lightHaptic()
        // Cancel any existing timer
        countdownTimer?.setEventHandler {}
        countdownTimer?.cancel()
        countdownTimer = nil
        DispatchQueue.main.async {
            self.countdownRemaining = self.soundDelaySeconds
            self.isPlayingCountdown = true
            self.showCountdownChip = self.soundDelaySeconds > 0
            print("[Sound] Countdown started (seconds=\(self.soundDelaySeconds)) id=\(id ?? "<nil>")")
        }
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.main)
        timer.schedule(deadline: .now() + 1.0, repeating: 1.0)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if self.countdownRemaining > 1 {
                self.countdownRemaining -= 1
                print("[Sound] Countdown tick -> \(self.countdownRemaining)s left")
            } else {
                self.countdownRemaining = 0
                self.isPlayingCountdown = false
                self.showCountdownChip = false
                print("[Sound] Countdown finished, playing...")
                self.playSound(id: id)
                self.selectedUserSoundSlot = nil
                self.countdownTimer?.cancel()
                self.countdownTimer = nil
            }
        }
        countdownTimer = timer
        timer.resume()
    }
}

// MARK: - Configuration
private extension CameraViewModel {
    func configureSession() {
        DispatchQueue.main.async { self.isSwitchingDevice = true }
        session.beginConfiguration()
        session.sessionPreset = .photo

        // Input (Guide: Switching Front/Back and Specific Lenses)
        // Restore last lens or default to Wide Back
        let desiredLens = restoredLensPreference() ?? .wideBack
        let resolved = lensResolver.resolveBestDevice(for: desiredLens)
            ?? lensResolver.resolveBestDevice(for: .wideBack)
            ?? lensResolver.resolveBestDevice(for: .front)

        guard let (initialDevice, initialLens) = resolved else {
            session.commitConfiguration()
            return
        }
        do {
            let videoInput = try AVCaptureDeviceInput(device: initialDevice)
            if session.canAddInput(videoInput) {
                session.addInput(videoInput)
                self.videoDeviceInput = videoInput
            }
        } catch {
            session.commitConfiguration()
            return
        }

        // Output
        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
            if #available(iOS 16.0, *) {
                // Use maxPhotoDimensions instead of deprecated high-res flags.
                // Choose the largest supported dimension by area.
                let active = initialDevice.activeFormat
                if let best = active.supportedMaxPhotoDimensions.max(by: { (lhs, rhs) in
                    let lArea = Int(lhs.width) * Int(lhs.height)
                    let rArea = Int(rhs.width) * Int(rhs.height)
                    return lArea < rArea
                }) {
                    photoOutput.maxPhotoDimensions = best
                }
            }
        }

        session.commitConfiguration()
        isSessionConfigured = true

        // Save and apply defaults
        DispatchQueue.main.async {
            self.activeLens = initialLens
            if initialLens.isBack { self.lastBackLens = initialLens }
            self.persistLensPreference(current: initialLens)
            self.zoomFactor = 1.0
        }

        // Configure device AF/AE defaults and subject-area monitoring
        configureDeviceDefaults(initialDevice)
        observeSubjectAreaChanges(of: initialDevice)

        // Initialize zoom steps based on device capability
        updateZoomSteps(for: initialDevice)

        DispatchQueue.main.async { self.isSwitchingDevice = false }
    }

    func checkCameraAuthorization(completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                completion(granted)
            }
        case .denied, .restricted:
            completion(false)
        @unknown default:
            completion(false)
        }
    }

    func requestPhotoLibraryAccessIfNeeded() {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { _ in }
        }
    }

    func configureAudioSession() {
        #if os(iOS)
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playback, options: [.duckOthers])
            try audioSession.setActive(true, options: [])
            print("[Sound] configureAudioSession: category=\(audioSession.category.rawValue)")
        } catch {
            print("[Sound] configureAudioSession error: \(error)")
        }
        #endif
    }

    /// Ensures the audio session is configured and active before attempting playback
    func ensureAudioSessionActive() {
        #if os(iOS)
        let audioSession = AVAudioSession.sharedInstance()
        do {
            if audioSession.category != .playback {
                try audioSession.setCategory(.playback, options: [.duckOthers])
            }
            if !audioSession.isOtherAudioPlaying || !audioSession.isInputAvailable {
                // even if other audio is playing, activation is fine with mixWithOthers
            }
            try audioSession.setActive(true, options: [])
            debugAudioRoute(prefix: "ensureAudioSessionActive")
        } catch {
            print("[Sound] ensureAudioSessionActive error: \(error)")
        }
        #endif
    }

    func debugListBundleMP3s() {
        #if os(iOS)
        let bundle = Bundle.main
        let root = bundle.bundlePath
        let mp3sRoot = bundle.urls(forResourcesWithExtension: "mp3", subdirectory: nil)?.map { $0.lastPathComponent } ?? []
        let mp3sSounds = bundle.urls(forResourcesWithExtension: "mp3", subdirectory: "Resources/Sounds")?.map { $0.lastPathComponent } ?? []
        print("[Sound] Bundle root: \(root)")
        print("[Sound] MP3s at root: \(mp3sRoot)")
        print("[Sound] MP3s at Resources/Sounds: \(mp3sSounds)")
        #endif
    }

    func debugAudioRoute(prefix: String) {
        #if os(iOS)
        let r = AVAudioSession.sharedInstance().currentRoute
        let outs = r.outputs.map { $0.portType.rawValue + "(" + $0.portName + ")" }.joined(separator: ", ")
        print("[Sound] Route[\(prefix)]: \(outs)")
        #endif
    }

    func playSound() { playSound(id: nil) }

    /// Play a sound by its SoundLibrary id. If id is nil or not found, falls back to the first available sound or a system tick.
    func playSound(id: String?) {
        #if os(iOS)
        ensureAudioSessionActive()
        // Try SoundPool first if we can resolve an id in the registry
        var resolvedItem: SoundItem?
        if let id, let it = SoundLibrary.item(for: id) { resolvedItem = it }
        if resolvedItem == nil {
            for defId in SoundLibrary.defaultIds { if let it = SoundLibrary.item(for: defId) { resolvedItem = it; break } }
        }
        if resolvedItem == nil { resolvedItem = SoundLibrary.all.first }
        if let it = resolvedItem {
            let ok = SoundPool.shared.play(id: it.id)
            if ok {
                DispatchQueue.main.async {
                    self.fallbackMessage = "Playing sound"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.fallbackMessage = nil }
                }
                print("[Sound] Played via SoundPool id=\(it.id)")
                return
            } else {
                print("[Sound] SoundPool miss for id=\(it.id) — falling back to URL path")
            }
        }
        let url: URL? = {
            if let it = resolvedItem, let u = SoundLibrary.url(for: it) { return u }
            return nil
        }()
        if let url {
            print("[Sound] Resolved URL: \(url.lastPathComponent)")
            // Primary path: AVAudioEngine (SoundPlayer)
            do {
                try SoundPlayer.shared.startEngineIfNeeded()
                SoundPlayer.shared.play(url: url, volume: 1.0)
                DispatchQueue.main.async {
                    self.fallbackMessage = "Playing sound"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.fallbackMessage = nil }
                }
                return
            } catch {
                print("[Sound] Engine start error: \(error). Falling back to AVAudioPlayer")
            }
            do {
                audioPlayer = try AVAudioPlayer(contentsOf: url)
                audioPlayer?.numberOfLoops = 0
                audioPlayer?.volume = 1.0
                audioPlayer?.prepareToPlay()
                if let dur = audioPlayer?.duration { print("[Sound] Player ready, duration=\(dur)s") }
                let ok = audioPlayer?.play() ?? false
                if ok {
                    print("[Sound] AVAudioPlayer playback started")
                    DispatchQueue.main.async {
                        self.fallbackMessage = "Playing sound"
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.fallbackMessage = nil }
                    }
                    return
                } else {
                    print("[Sound] AVAudioPlayer play() returned false; falling back to AVPlayer")
                }
            } catch {
                print("[Sound] AVAudioPlayer error: \(error); falling back to AVPlayer")
            }
            // Fallback to AVQueuePlayer (more robust for some cases)
            let item = AVPlayerItem(url: url)
            let q = self.avQueuePlayer ?? AVQueuePlayer()
            q.removeAllItems()
            q.insert(item, after: nil)
            q.volume = 1.0
            self.avQueuePlayer = q
            q.play()
            print("[Sound] AVQueuePlayer playback started")
            DispatchQueue.main.async {
                self.fallbackMessage = "Playing sound"
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.fallbackMessage = nil }
            }
            // Additional fallback: SystemSoundID (works best with short pcm-based assets)
            var soundID: SystemSoundID = 0
            let status = AudioServicesCreateSystemSoundID(url as CFURL, &soundID)
            if status == kAudioServicesNoError {
                AudioServicesPlaySystemSound(soundID)
                print("[Sound] SystemSoundID playback started")
                AudioServicesDisposeSystemSoundID(soundID)
                return
            } else {
                print("[Sound] SystemSoundID creation failed: status=\(status)")
            }
        } else {
            AudioServicesPlaySystemSound(1104)
            print("[Sound] Could not resolve URL for id=\(id ?? "<nil>"). Played system tick.")
        }
        #else
        AudioServicesPlaySystemSound(1104)
        #endif
    }

    // MARK: - Haptics
    func lightHaptic() {
        #if canImport(UIKit)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
        #endif
    }

    func successHaptic() {
        #if canImport(UIKit)
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
        #endif
    }

    // MARK: - User Sounds persistence
    func restoredUserSoundIds() -> [String]? {
        if let arr = UserDefaults.standard.array(forKey: defaultsKeyUserSounds) as? [String], !arr.isEmpty {
            return arr
        }
        return nil
    }

    func persistUserSoundIds(_ ids: [String]) {
        UserDefaults.standard.set(ids, forKey: defaultsKeyUserSounds)
    }
}

// MARK: - Lens Switching / Focus Control
extension CameraViewModel {
    /// Switch to a requested lens using resolver + fallbacks. Wraps changes in begin/commit (Guide: Switching).
    func switchTo(lens requested: LensKind) {
        sessionQueue.async {
            guard let (device, resolved) = self.lensResolver.resolveBestDevice(for: requested) else { return }
            do { try self.switchToDevice(device, resolvedLens: resolved, requestedLens: requested) } catch { }
        }
    }

    /// Toggle front/back while remembering last back lens (Guide: UI/UX + Switching)
    func toggleFrontBack() {
        sessionQueue.async {
            let target: LensKind = self.isUsingBackCamera ? .front : (self.lastBackLens)
            guard let (device, resolved) = self.lensResolver.resolveBestDevice(for: target) else { return }
            do { try self.switchToDevice(device, resolvedLens: resolved, requestedLens: target) } catch { }
        }
    }

    /// Handle tap-to-focus/exposure from UI with device-space point and normalized view-space point for reticle (Guide: Touch‑to‑Focus & Exposure)
    func handleTap(devicePoint: CGPoint, normalizedViewPoint: CGPoint) {
        // Reticle UI on main
        DispatchQueue.main.async {
            self.lastTapNormalizedPoint = normalizedViewPoint
        }
        // Configure device focus/exposure on session queue
        sessionQueue.async {
            guard let device = self.videoDeviceInput?.device else { return }
            self.setFocusExposure(on: device, at: devicePoint, preferAuto: true)
        }
        // Hide reticle after a short delay
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.lastTapNormalizedPoint = nil
        }
    }

    // MARK: - Flash & Zoom public API
    func toggleFlash() { flashEnabled.toggle() }

    /// Sets one of the discrete zoom steps representing LENS choices (0.5x = Ultra‑Wide, 1x = Wide, 5x = Telephoto).
    func setZoomStep(_ step: CGFloat) {
        // Remember desired base zoom of 1.0 after lens switch
        pendingZoomFactor = 1.0

        if step <= 0.5, lensAvailability.ultraWideBack {
            if activeLens != .ultraWideBack { switchTo(lens: .ultraWideBack) } else { setZoom(to: 1.0) }
        } else if step < 2.0, lensAvailability.wideBack {
            if activeLens != .wideBack { switchTo(lens: .wideBack) } else { setZoom(to: 1.0) }
        } else if lensAvailability.telephotoBack {
            if activeLens != .telephotoBack { switchTo(lens: .telephotoBack) } else { setZoom(to: 1.0) }
        } else if lensAvailability.wideBack {
            if activeLens != .wideBack { switchTo(lens: .wideBack) } else { setZoom(to: 1.0) }
        }
    }

    /// Applies a specific zoom factor to the currently active device (clamped to supported range).
    func setZoom(to factor: CGFloat) {
        sessionQueue.async {
            guard let device = self.videoDeviceInput?.device else { return }
            self.setZoomFactorDirect(on: device, to: factor)
        }
    }

    func playRandomSound() {
        let id = SoundLibrary.randomItem()?.id
        DispatchQueue.main.async { self.selectedUserSoundSlot = nil }
        playDelayedSound(id: id, restart: true)
    }

    func playUserSound(slot: Int) {
        guard slot >= 0 && slot < userSoundIds.count else { return }
        let id = userSoundIds[slot]
        DispatchQueue.main.async { self.selectedUserSoundSlot = slot }
        print("[Sound] User sound pressed slot=\(slot) id=\(id)")
        playDelayedSound(id: id, restart: true)
    }

    func setUserSound(slot: Int, to id: String) {
        guard slot >= 0 else { return }
        var ids = userSoundIds
        while ids.count <= slot { ids.append(SoundLibrary.defaultIds.first ?? "squeak") }
        ids[slot] = id
        DispatchQueue.main.async { self.userSoundIds = ids }
        persistUserSoundIds(ids)
    }
}

// MARK: - Internal helpers (device switching, focus/exposure, observers)
private extension CameraViewModel {
    func switchToDevice(_ newDevice: AVCaptureDevice, resolvedLens: LensKind, requestedLens: LensKind) throws {
        let newInput = try AVCaptureDeviceInput(device: newDevice)

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if let current = videoDeviceInput {
            session.removeInput(current)
        }
        if session.canAddInput(newInput) {
            session.addInput(newInput)
            videoDeviceInput = newInput
        } else {
            // Restore previous input on failure
            if let current = videoDeviceInput { session.addInput(current) }
            return
        }

        // Outputs remain attached (photoOutput). No change needed for basic lens switch.

        // Re-bind observers for the new device
        unobserveSubjectAreaChanges()
        observeSubjectAreaChanges(of: newDevice)

        // Apply AF/AE defaults post-switch
        configureDeviceDefaults(newDevice)

        // Apply any pending zoom request and recompute available steps
        applyPendingZoomIfNeeded(on: newDevice)
        updateZoomSteps(for: newDevice)

        // Update state + persistence
        DispatchQueue.main.async {
            self.activeLens = resolvedLens
            if resolvedLens.isBack { self.lastBackLens = resolvedLens }
            self.persistLensPreference(current: resolvedLens)
            // Disable flash for front or if hardware lacks it
            #if os(iOS)
            if !newDevice.hasFlash || !resolvedLens.isBack { self.flashEnabled = false }
            #endif
            if requestedLens != resolvedLens {
                self.fallbackMessage = self.fallbackText(for: requestedLens, used: resolvedLens)
                // Clear message after brief display
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { self.fallbackMessage = nil }
            }
        }
    }

    func configureDeviceDefaults(_ device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            // Enable subject-area monitoring for refocus events (Guide: Subject‑Area Changes)
            #if os(iOS)
            if device.isSubjectAreaChangeMonitoringEnabled == false {
                device.isSubjectAreaChangeMonitoringEnabled = true
            }
            #endif
            // Continuous AF/AE as good defaults (Guide: Good Defaults for Pets)
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            } else if device.isFocusModeSupported(.autoFocus) {
                device.focusMode = .autoFocus
            }
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            } else if device.isExposureModeSupported(.autoExpose) {
                device.exposureMode = .autoExpose
            }
            device.unlockForConfiguration()
        } catch { }
    }

    func setFocusExposure(on device: AVCaptureDevice, at point: CGPoint, preferAuto: Bool) {
        do {
            try device.lockForConfiguration()
            // Focus
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = point
                if preferAuto, device.isFocusModeSupported(.autoFocus) {
                    device.focusMode = .autoFocus
                } else if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
            }
            // Exposure
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = point
                if preferAuto, device.isExposureModeSupported(.autoExpose) {
                    device.exposureMode = .autoExpose
                } else if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
            }
            device.unlockForConfiguration()
        } catch { }
    }

    func recenterFocusAndExposure() {
        guard let device = videoDeviceInput?.device else { return }
        let center = CGPoint(x: 0.5, y: 0.5)
        setFocusExposure(on: device, at: center, preferAuto: false)
    }

    // MARK: - Zoom helpers
    func setZoomFactorDirect(on device: AVCaptureDevice, to factor: CGFloat) {
        #if os(iOS)
        let minZ = device.minAvailableVideoZoomFactor
        let maxZ = device.maxAvailableVideoZoomFactor
        let newZ = max(minZ, min(maxZ, factor))
        #else
        let newZ = factor
        #endif
        do {
            try device.lockForConfiguration()
            #if os(iOS)
            device.ramp(toVideoZoomFactor: newZ, withRate: 8.0)
            #endif
            device.unlockForConfiguration()
            DispatchQueue.main.async { self.zoomFactor = newZ }
        } catch { }
    }

    func applyPendingZoomIfNeeded(on device: AVCaptureDevice) {
        if let target = pendingZoomFactor {
            pendingZoomFactor = nil
            setZoomFactorDirect(on: device, to: target)
        }
    }

    func updateZoomSteps(for device: AVCaptureDevice) {
        var steps: [CGFloat] = []
        if lensAvailability.ultraWideBack { steps.append(0.5) }
        if lensAvailability.wideBack { steps.append(1.0) }
        if lensAvailability.telephotoBack { steps.append(5.0) }
        DispatchQueue.main.async { self.availableZoomFactors = steps }
    }

    func observeSubjectAreaChanges(of device: AVCaptureDevice) {
        #if os(iOS)
        let center = NotificationCenter.default
        subjectAreaObserver = center.addObserver(
            forName: .AVCaptureDeviceSubjectAreaDidChange, object: device, queue: .main
        ) { [weak self] _ in
            // Guide: Subject‑Area Changes — re-center AF/AE (could also respect last tap)
            self?.recenterFocusAndExposure()
        }
        #else
        subjectAreaObserver = nil
        #endif
    }

    func unobserveSubjectAreaChanges() {
        if let obs = subjectAreaObserver {
            NotificationCenter.default.removeObserver(obs)
            subjectAreaObserver = nil
        }
    }

    func fallbackText(for requested: LensKind, used resolved: LensKind) -> String {
        switch (requested, resolved) {
        case (.ultraWideBack, .wideBack): return "Ultra‑Wide not available — using Wide"
        case (.telephotoBack, .wideBack): return "Telephoto not available — using Wide"
        default: return "Switched to \(resolved.rawValue)"
        }
    }

    func restoredLensPreference() -> LensKind? {
        let s = UserDefaults.standard.string(forKey: defaultsKeyActiveLens)
        if let raw = s, let kind = LensKind(rawValue: raw) { return kind }
        return nil
    }

    func persistLensPreference(current: LensKind) {
        UserDefaults.standard.set(current.rawValue, forKey: defaultsKeyActiveLens)
        if current.isBack {
            UserDefaults.standard.set(current.rawValue, forKey: defaultsKeyLastBackLens)
            lastBackLens = current
        } else {
            if let s = UserDefaults.standard.string(forKey: defaultsKeyLastBackLens), let k = LensKind(rawValue: s) {
                lastBackLens = k
            }
        }
    }
}

// MARK: - Manual Sound Tests (Public)
extension CameraViewModel {
    func playNow(id: String?) {
        print("[Sound] playNow requested id=\(id ?? "<nil>")")
        playSound(id: id)
    }

    func speakTest() {
        #if canImport(UIKit)
        let speech = AVSpeechSynthesizer()
        let utt = AVSpeechUtterance(string: "Beep")
        utt.rate = AVSpeechUtteranceDefaultSpeechRate
        speech.speak(utt)
        print("[Sound] AVSpeechSynthesizer test spoken")
        #endif
    }
}

// MARK: - AVCapturePhotoCaptureDelegate
extension CameraViewModel: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error = error {
            print("[Camera] didFinishProcessingPhoto error: \(error)")
        }
        guard error == nil, let data = photo.fileDataRepresentation() else {
            DispatchQueue.main.async { self.isCapturing = false }
            return
        }
        PHPhotoLibrary.shared().performChanges({
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: data, options: nil)
        }) { [weak self] success, _ in
            if success {
                DispatchQueue.main.async { self?.successHaptic() }
            }
            DispatchQueue.main.async { self?.isCapturing = false }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let error = error {
            print("[Camera] didFinishCaptureFor error: \(error)")
            DispatchQueue.main.async { self.fallbackMessage = "Capture failed" }
        }
        DispatchQueue.main.async { self.isCapturing = false }
    }
}
