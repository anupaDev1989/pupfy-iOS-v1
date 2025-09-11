//
//  LensResolver.swift
//  pupfy
//
//  Implements the guide's "Capability Discovery" and "LensResolver + fallback" logic.
//  - Discovers available lenses per device.
//  - Resolves a requested LensKind to the best available AVCaptureDevice, applying graceful fallbacks.
//

import Foundation
import AVFoundation

#if false

/// Mirrors the guide's LensKind set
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

/// Capability map used to gate UI and drive fallbacks (Guide: Capability Discovery)
struct LensAvailability: Equatable {
    let ultraWideBack: Bool
    let wideBack: Bool
    let telephotoBack: Bool
    let front: Bool

    var anyBack: Bool { ultraWideBack || wideBack || telephotoBack }
}

/// Resolves requested lenses to concrete AVCaptureDevice with fallbacks per the guide.
/// - Ultra‑Wide → fallback to Wide
/// - Telephoto → fallback to Wide
/// - Front → prefer TrueDepth, else front Wide
final class LensResolver {

    // Discover availability using AVCaptureDevice.DiscoverySession (Guide: Capability Discovery)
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
        // Non-iOS: return no capabilities to prevent accidental use
        return LensAvailability(ultraWideBack: false, wideBack: false, telephotoBack: false, front: false)
        #endif
    }

    /// Resolve the best device for a requested lens. Returns both the device and the actual lens used after fallback.
    func resolveBestDevice(for requested: LensKind) -> (device: AVCaptureDevice, resolved: LensKind)? {
        #if os(iOS)
        switch requested {
        case .ultraWideBack:
            if let d = device(for: .builtInUltraWideCamera, position: .back) {
                return (d, .ultraWideBack)
            }
            // Fallback → Wide
            if let d = device(for: .builtInWideAngleCamera, position: .back) {
                return (d, .wideBack)
            }
            return nil

        case .wideBack:
            if let d = device(for: .builtInWideAngleCamera, position: .back) {
                return (d, .wideBack)
            }
            // No fallback beyond Wide for back cameras
            // Try other backs as absolute last resort (should rarely happen)
            if let d = device(for: .builtInUltraWideCamera, position: .back) {
                return (d, .ultraWideBack)
            }
            if let d = device(for: .builtInTelephotoCamera, position: .back) {
                return (d, .telephotoBack)
            }
            return nil

        case .telephotoBack:
            if let d = device(for: .builtInTelephotoCamera, position: .back) {
                return (d, .telephotoBack)
            }
            // Fallback → Wide
            if let d = device(for: .builtInWideAngleCamera, position: .back) {
                return (d, .wideBack)
            }
            return nil

        case .front:
            // Prefer TrueDepth when present
            if let d = device(for: .builtInTrueDepthCamera, position: .front) {
                return (d, .front)
            }
            // Fallback to front Wide
            if let d = device(for: .builtInWideAngleCamera, position: .front) {
                return (d, .front)
            }
            return nil
        }
        #else
        return nil
        #endif
    }

    // MARK: - Helpers

    private func device(for deviceType: AVCaptureDevice.DeviceType, position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let session = AVCaptureDevice.DiscoverySession(deviceTypes: [deviceType], mediaType: .video, position: position)
        return session.devices.first
    }
}

#endif
