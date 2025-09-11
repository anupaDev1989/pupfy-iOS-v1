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
    @Published var soundDelaySeconds: Int = 3
    @Published var isPlayingCountdown = false
    @Published var cameraAuthorized = false
    @Published var permissionDenied = false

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

    override init() {
        super.init()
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
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    func playDelayedSound() {
        guard !isPlayingCountdown else { return }
        lightHaptic()
        DispatchQueue.main.async {
            self.isPlayingCountdown = true
        }
        let delay = soundDelaySeconds
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(delay)) { [weak self] in
            guard let self else { return }
            self.playSound()
            DispatchQueue.main.async { self.isPlayingCountdown = false }
        }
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
        }

        // Configure device AF/AE defaults and subject-area monitoring
        configureDeviceDefaults(initialDevice)
        observeSubjectAreaChanges(of: initialDevice)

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
            // .defaultToSpeaker is only valid with .playAndRecord; remove to avoid runtime error
            try audioSession.setCategory(.playback, options: [.mixWithOthers])
            try audioSession.setActive(true)
        } catch {
            // Fallback will still work via system sound
        }
        #endif
    }

    func playSound() {
        #if os(iOS)
        if let url = Bundle.main.url(forResource: "pet-squeak", withExtension: "mp3") {
            do {
                audioPlayer = try AVAudioPlayer(contentsOf: url)
                audioPlayer?.prepareToPlay()
                audioPlayer?.play()
            } catch {
                // Fallback to a system sound (e.g., 1104 - Tock)
                AudioServicesPlaySystemSound(1104)
            }
        } else {
            AudioServicesPlaySystemSound(1104)
        }
        #else
        AudioServicesPlaySystemSound(1104)
        #endif
    }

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

        // Update state + persistence
        DispatchQueue.main.async {
            self.activeLens = resolvedLens
            if resolvedLens.isBack { self.lastBackLens = resolvedLens }
            self.persistLensPreference(current: resolvedLens)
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
