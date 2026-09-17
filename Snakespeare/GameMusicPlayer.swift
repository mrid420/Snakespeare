//
//  GameMusicPlayer.swift
//  Snakespeare
//

import AVFoundation
import Foundation
import SwiftUI

/// Music (lobby + in-run beds) and SFX (everything else). Both on until the player turns them off.
@Observable
@MainActor
final class AppAudioSettings {
    static let shared = AppAudioSettings()

    private static let musicKey = "snakespeare.musicEnabled"
    private static let sfxKey = "snakespeare.sfxEnabled"

    var musicEnabled: Bool {
        didSet {
            UserDefaults.standard.set(musicEnabled, forKey: Self.musicKey)
            GameMusicPlayer.applyAudioSettingsToAll()
        }
    }
    var sfxEnabled: Bool {
        didSet {
            UserDefaults.standard.set(sfxEnabled, forKey: Self.sfxKey)
            GameMusicPlayer.applyAudioSettingsToAll()
        }
    }

    init() {
        musicEnabled = Self.load(key: Self.musicKey, default: true)
        sfxEnabled = Self.load(key: Self.sfxKey, default: true)
    }

    private static func load(key: String, default fallback: Bool) -> Bool {
        guard UserDefaults.standard.object(forKey: key) != nil else { return fallback }
        return UserDefaults.standard.bool(forKey: key)
    }
}

/// Loops lobby audio on the start menu, the in-run bed, and HUD one-shots.
@MainActor
final class GameMusicPlayer {
    enum Effect: String {
        case hint = "Hint"
        case pause = "Pause Fx"
        case purge = "Purge"
        case gameStart = "gamestart"
        case die = "die"
        case win = "win"
        case winFireworks = "win_fireworks"
    }

    private static let eatClips = ["E1", "E2", "E3", "E4", "E5", "E6", "E7.1"]
    private static let loopVolume: Float = 0.45

    private var player: AVAudioPlayer?
    private var lobbyPlayer: AVAudioPlayer?
    private var effectPlayers: [AVAudioPlayer] = []
    private var eatIndex = 0
    private static var prepared: AVAudioPlayer?
    private static var preparedLobby: AVAudioPlayer?
    private static let clicks = GameMusicPlayer()
    private static var livePlayers: [WeakPlayer] = []

    private struct WeakPlayer {
        weak var value: GameMusicPlayer?
    }

    init() {
        Self.livePlayers.append(WeakPlayer(value: self))
        Self.livePlayers.removeAll { $0.value == nil }
    }

    static func applyAudioSettingsToAll() {
        let volume = currentMusicVolume
        prepared?.volume = volume
        preparedLobby?.volume = volume
        livePlayers.removeAll { $0.value == nil }
        for box in livePlayers {
            box.value?.applyAudioSettings()
        }
    }

    private func applyAudioSettings() {
        let volume = Self.currentMusicVolume
        player?.volume = volume
        lobbyPlayer?.volume = volume
        if !AppAudioSettings.shared.sfxEnabled {
            stopEffects()
        }
    }

    private func stopEffects() {
        for sfx in effectPlayers {
            sfx.stop()
        }
        effectPlayers.removeAll()
    }

    private static var currentMusicVolume: Float {
        AppAudioSettings.shared.musicEnabled ? loopVolume : 0
    }

    /// Decode tracks on the start menu so the first tap does not wait on I/O.
    static func prewarm() {
        if prepared == nil {
            prepared = makeLoopPlayer()
        }
        if preparedLobby == nil {
            preparedLobby = makeLobbyPlayer()
        }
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
        player?.volume = Self.currentMusicVolume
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
        player?.volume = Self.currentMusicVolume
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

    func playLobby() {
        if lobbyPlayer == nil {
            lobbyPlayer = Self.preparedLobby
            Self.preparedLobby = nil
            if lobbyPlayer == nil {
                lobbyPlayer = Self.makeLobbyPlayer()
            }
        }
        lobbyPlayer?.volume = Self.currentMusicVolume
        guard lobbyPlayer?.isPlaying == false else { return }
        lobbyPlayer?.play()
    }

    func pauseLobby() {
        lobbyPlayer?.pause()
    }

    func stopLobby() {
        lobbyPlayer?.stop()
        lobbyPlayer?.currentTime = 0
    }

    func playEffect(_ effect: Effect) {
        playClip(effect.rawValue, ext: effect == .gameStart ? "m4a" : "aac")
    }

    /// `Hint.aac` for every control tap. Shared so menus without a run player still click.
    static func playClick() {
        clicks.playEffect(.hint)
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
        guard AppAudioSettings.shared.sfxEnabled else { return }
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
        loopingPlayer(resource: "Snakespare BG Loop", enableRate: true)
    }

    private static func makeLobbyPlayer() -> AVAudioPlayer? {
        loopingPlayer(resource: "lobby", enableRate: false)
    }

    private static func loopingPlayer(resource: String, enableRate: Bool) -> AVAudioPlayer? {
        guard let url = audioURL(resource: resource, ext: "aac") else { return nil }
        do {
            try activateSession()
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            player.volume = currentMusicVolume
            if enableRate {
                player.enableRate = true
                player.rate = 1
            }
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

/// Plain chrome with `Hint.aac` on trigger. Use instead of `.plain` on in-app buttons.
struct MenuClickButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) {
            GameMusicPlayer.playClick()
            configuration.trigger()
        } label: {
            configuration.label
        }
        .buttonStyle(.plain)
    }
}

extension PrimitiveButtonStyle where Self == MenuClickButtonStyle {
    static var menuClick: MenuClickButtonStyle { MenuClickButtonStyle() }
}
