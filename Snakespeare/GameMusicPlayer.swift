//
//  GameMusicPlayer.swift
//  Snakespeare
//

import AVFoundation
import Foundation

/// Loops `Snakespare BG Loop.aac` while a run is in progress, and plays HUD one-shots.
final class GameMusicPlayer {
    enum Effect: String {
        case hint = "Hint"
        case pause = "Pause Fx"
        case purge = "Purge"
    }

    private static let eatClips = ["E1", "E2", "E3", "E4", "E5", "E6", "E7.1"]

    private var player: AVAudioPlayer?
    private var effectPlayers: [AVAudioPlayer] = []
    private var eatIndex = 0
    private static var prepared: AVAudioPlayer?

    /// Decode the track on the start menu so the first run does not wait on I/O.
    static func prewarm() {
        guard prepared == nil else { return }
        prepared = makeLoopPlayer()
    }

    func play() {
        if player == nil {
            player = Self.prepared
            Self.prepared = nil
            if player == nil {
                player = Self.makeLoopPlayer()
            }
        }
        player?.enableRate = true
        player?.rate = 1
        player?.currentTime = 0
        player?.play()
    }

    /// AVAudioPlayer only honors 0.5...2.0. A hint uses the floor so the track drags with the world.
    func setPlaybackRate(_ rate: Float) {
        player?.enableRate = true
        player?.rate = min(max(rate, 0.5), 2)
    }

    func resume() {
        if player == nil {
            play()
            return
        }
        guard player?.isPlaying == false else { return }
        player?.play()
    }

    func pause() {
        player?.pause()
    }

    func stop() {
        player?.stop()
        player?.currentTime = 0
    }

    func playEffect(_ effect: Effect) {
        playClip(effect.rawValue)
    }

    func resetEatCycle() {
        eatIndex = 0
    }

    /// Next nibble in E1…E6, E7.1, then back to E1. Classic uses a single `eat_classic` clip.
    func playEat(classic: Bool) {
        if classic {
            playClip("eat_classic", ext: "m4a")
            return
        }
        let name = Self.eatClips[eatIndex % Self.eatClips.count]
        eatIndex += 1
        playClip(name)
    }

    private func playClip(_ resource: String, ext: String = "aac") {
        guard let url = Self.audioURL(resource: resource, ext: ext) else { return }
        do {
            try Self.activateSession()
            let sfx = try AVAudioPlayer(contentsOf: url)
            sfx.prepareToPlay()
            sfx.play()
            effectPlayers.append(sfx)
            effectPlayers.removeAll { !$0.isPlaying && $0 !== sfx }
        } catch {
            return
        }
    }

    private static func makeLoopPlayer() -> AVAudioPlayer? {
        guard let url = audioURL(resource: "Snakespare BG Loop", ext: "aac") else { return nil }
        do {
            try activateSession()
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            player.volume = 0.45
            player.enableRate = true
            player.rate = 1
            player.prepareToPlay()
            return player
        } catch {
            return nil
        }
    }

    private static func activateSession() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try AVAudioSession.sharedInstance().setActive(true)
    }

    private static func audioURL(resource: String, ext: String) -> URL? {
        let bundle = Bundle.main
        let folders = ["assets/audio/Eating", "assets/audio", "audio/Eating", "audio", "assets"]
        for folder in folders {
            if let url = bundle.url(forResource: resource, withExtension: ext, subdirectory: folder) {
                return url
            }
        }
        if let url = bundle.url(forResource: resource, withExtension: ext) {
            return url
        }
        guard let root = bundle.resourceURL,
              let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
            return nil
        }
        let wanted = "\(resource).\(ext)"
        for case let url as URL in enumerator where url.lastPathComponent == wanted {
            return url
        }
        return nil
    }
}
