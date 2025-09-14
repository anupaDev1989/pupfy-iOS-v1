//
//  SoundPool.swift
//  pupfy
//
//  Preloads AVAudioPlayer instances for each registered sound so playback is immediate and reliable.
//

import Foundation
import AVFoundation
#if os(iOS)
import AVFAudio
#endif

final class SoundPool {
    static let shared = SoundPool()

    private var players: [String: AVAudioPlayer] = [:]
    private let sync = DispatchQueue(label: "sound.pool.sync")

    private init() {}

    func warm() {
        #if os(iOS)
        sync.async {
            for item in SoundLibrary.all {
                guard let url = SoundLibrary.url(for: item) else { continue }
                do {
                    let p = try AVAudioPlayer(contentsOf: url)
                    p.numberOfLoops = 0
                    p.volume = 1.0
                    p.prepareToPlay()
                    self.players[item.id] = p
                    print("[SoundPool] Warmed \(item.id) -> \(url.lastPathComponent)")
                } catch {
                    print("[SoundPool] Failed to warm \(item.id): \(error)")
                }
            }
        }
        #endif
    }

    @discardableResult
    func play(id: String) -> Bool {
        #if os(iOS)
        return sync.sync {
            guard let p = self.players[id] else { return false }
            if p.isPlaying { p.stop() }
            p.currentTime = 0
            let ok = p.play()
            if ok { print("[SoundPool] Played \(id) from cache") }
            return ok
        }
        #else
        return false
        #endif
    }

    func stopAll() {
        #if os(iOS)
        sync.sync {
            for (_, p) in self.players { if p.isPlaying { p.stop() } }
        }
        #endif
    }
}
