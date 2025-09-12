//
//  SoundPlayer.swift
//  pupfy
//
//  Centralized audio playback using AVAudioEngine + AVAudioPlayerNode
//  for robust, low-latency playback across simulator and device.
//

import Foundation
import AVFoundation
#if os(iOS)
import AVFAudio
#endif

final class SoundPlayer {
    static let shared = SoundPlayer()

    private let queue = DispatchQueue(label: "sound.player.queue")
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private var currentFile: AVAudioFile?

    private init() {
        #if os(iOS)
        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: nil)
        engine.prepare()
        #endif
    }

    func startEngineIfNeeded() throws {
        #if os(iOS)
        if !engine.isRunning {
            try engine.start()
        }
        #endif
    }

    func stop() {
        #if os(iOS)
        queue.sync {
            if self.playerNode.isPlaying { self.playerNode.stop() }
            self.engine.pause()
        }
        #endif
    }

    func play(url: URL, volume: Float = 1.0) {
        #if os(iOS)
        queue.async {
            do {
                let file = try AVAudioFile(forReading: url)
                self.currentFile = file
                if !self.engine.isRunning {
                    try self.engine.start()
                }
                if self.playerNode.isPlaying { self.playerNode.stop() }
                self.playerNode.volume = volume
                self.playerNode.scheduleFile(file, at: nil, completionHandler: nil)
                self.playerNode.play()
                print("[Sound] AVAudioEngine playback started")
            } catch {
                print("[Sound] AVAudioEngine error: \(error)")
            }
        }
        #else
        // non-iOS: no-op
        #endif
    }
}
