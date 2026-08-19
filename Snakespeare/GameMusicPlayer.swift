//
//  GameMusicPlayer.swift
//  Snakespeare
//

import AVFoundation
import Foundation

/// Loops `snakejazz.mp3` while a run is in progress.
final class GameMusicPlayer {
    private var player: AVAudioPlayer?

    func play() {
        if player == nil {
            prepare()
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

    private func prepare() {
        guard let url = Self.audioURL() else { return }

        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            player.volume = 0.45
            player.enableRate = true
            player.rate = 1
            player.prepareToPlay()
            self.player = player
        } catch {
            self.player = nil
        }
    }

    private static func audioURL() -> URL? {
        let bundle = Bundle.main
        if let url = bundle.url(forResource: "snakejazz", withExtension: "mp3", subdirectory: "assets") {
            return url
        }
        return bundle.url(forResource: "snakejazz", withExtension: "mp3")
    }
}
