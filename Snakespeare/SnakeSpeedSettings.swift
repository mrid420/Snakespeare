//
//  SnakeSpeedSettings.swift
//  Snakespeare
//

import Foundation
import SwiftUI

/// Play-mode cruise speed. Each mode keeps its own default. Tutorials always run at `tutorial`.
enum SnakeSpeed {
    static let minimum: CGFloat = 100
    static let maximum: CGFloat = 220
    static let tutorial: CGFloat = 150

    static func defaultPlay(for mode: GameMode) -> CGFloat {
        switch mode {
        case .dailyWord: return 185
        case .classic: return 220
        case .timeAttack: return 170
        }
    }

    static func clamp(_ value: CGFloat) -> CGFloat {
        min(max(value.rounded(), minimum), maximum)
    }

    static func playCruise(for mode: GameMode) -> CGFloat {
        defaultPlay(for: mode)
    }
}

@Observable
@MainActor
final class SnakeSpeedSettings {
    var daily: CGFloat {
        didSet { persist(.dailyWord, current: daily, assign: { daily = $0 }) }
    }
    var classic: CGFloat {
        didSet { persist(.classic, current: classic, assign: { classic = $0 }) }
    }
    var timeAttack: CGFloat {
        didSet { persist(.timeAttack, current: timeAttack, assign: { timeAttack = $0 }) }
    }

    init() {
        daily = SnakeSpeed.playCruise(for: .dailyWord)
        classic = SnakeSpeed.playCruise(for: .classic)
        timeAttack = SnakeSpeed.playCruise(for: .timeAttack)
    }

    func speed(for mode: GameMode) -> CGFloat {
        switch mode {
        case .dailyWord: daily
        case .classic: classic
        case .timeAttack: timeAttack
        }
    }

    func setSpeed(_ value: CGFloat, for mode: GameMode) {
        switch mode {
        case .dailyWord: daily = value
        case .classic: classic = value
        case .timeAttack: timeAttack = value
        }
    }

    func setAllPlaySpeeds(_ value: CGFloat) {
        let clamped = SnakeSpeed.clamp(value)
        daily = clamped
        classic = clamped
        timeAttack = clamped
    }

    private func persist(_: GameMode, current: CGFloat, assign: (CGFloat) -> Void) {
        let clamped = SnakeSpeed.clamp(current)
        if clamped != current {
            assign(clamped)
        }
    }
}

/// Square-thumb slider; live value sits at the top-right of the track.
struct SquareSpeedSlider: View {
    @Binding var value: CGFloat
    var range: ClosedRange<CGFloat> = SnakeSpeed.minimum...SnakeSpeed.maximum
    var isEnabled: Bool = true
    var caption: String? = nil
    var accessibilityName: String = "Speed"

    @Environment(AppAppearance.self) private var appearance

    private let handle: CGFloat = 14
    private let trackHeight: CGFloat = 3
    private let width: CGFloat = 240

    var body: some View {
        let display = Int(value.rounded())
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let caption {
                    Text(caption)
                        .font(.custom("HelveticaNeue", size: 22))
                        .foregroundStyle(appearance.ink)
                }
                Spacer(minLength: 0)
                Text("\(display) pt/s")
                    .font(.custom("HelveticaNeue", size: 22))
                    .foregroundStyle(appearance.ink)
                    .frame(minWidth: 72, alignment: .trailing)
            }
            GeometryReader { geo in
                let usable = max(geo.size.width - handle, 1)
                let t = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
                let x = min(max(t, 0), 1) * usable

                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(appearance.ink.opacity(0.22))
                        .frame(height: trackHeight)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    Rectangle()
                        .fill(appearance.ink)
                        .frame(width: handle, height: handle)
                        .offset(x: x)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            guard isEnabled else { return }
                            let raw = (drag.location.x - handle / 2) / usable
                            let clamped = min(max(raw, 0), 1)
                            value = (range.lowerBound + clamped * (range.upperBound - range.lowerBound)).rounded()
                        }
                )
                .allowsHitTesting(isEnabled)
            }
            .frame(height: handle)
        }
        .frame(width: width)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName)
        .accessibilityValue("\(display) pt/s")
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            switch direction {
            case .increment:
                value = min(value + 1, range.upperBound)
            case .decrement:
                value = max(value - 1, range.lowerBound)
            @unknown default:
                break
            }
        }
    }
}

struct SettingsMenuColumn: View {
    var onBack: () -> Void
    /// Pause / game-over settings show one speed slider for the current mode.
    /// Start screen uses a universal slider that sets every play mode.
    var playMode: GameMode? = nil
    var isTutorial: Bool = false

    @Environment(SnakeSpeedSettings.self) private var speedSettings
    @Environment(AppAppearance.self) private var appearance
    @Environment(AppAudioSettings.self) private var audioSettings
    @Environment(\.openURL) private var openURL
    @State private var adsConsent = AdsConsent.shared
    @State private var showingColorThemes = false

    private static let privacyURL = URL(string: "https://www.snakespeare.xyz/privacy")!
    private static let termsURL = URL(string: "https://www.snakespeare.xyz/terms")!

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if showingColorThemes {
                booleanToggleRow(
                    title: "invert colors",
                    isOn: appearance.invertColors,
                    toggle: { appearance.invertColors.toggle() }
                )
                settingsItem("back") { showingColorThemes = false }
                    .padding(.top, 8)
            } else {
                Text("speed")
                    .font(.custom("HelveticaNeue", size: 34))
                    .foregroundStyle(appearance.ink)
                if isTutorial {
                    SquareSpeedSlider(value: .constant(SnakeSpeed.tutorial), isEnabled: false)
                        .padding(.top, 6)
                        .padding(.bottom, 10)
                        .accessibilityHint("Fixed during tutorial")
                } else if let playMode {
                    SquareSpeedSlider(value: speedSettings.binding(for: playMode))
                        .padding(.top, 6)
                        .padding(.bottom, 10)
                } else {
                    SquareSpeedSlider(value: speedSettings.universalBinding)
                        .padding(.top, 6)
                        .padding(.bottom, 10)
                        .accessibilityHint("Applies to daily, classic, and time attack")
                }
                settingsItem("color themes") { showingColorThemes = true }
                booleanToggleRow(
                    title: "music",
                    isOn: audioSettings.musicEnabled,
                    toggle: { audioSettings.musicEnabled.toggle() }
                )
                booleanToggleRow(
                    title: "sfx",
                    isOn: audioSettings.sfxEnabled,
                    toggle: { audioSettings.sfxEnabled.toggle() },
                    accessibilityName: "SFX"
                )
                if adsConsent.isPrivacyOptionsRequired {
                    settingsItem("ads") {
                        Task { await adsConsent.presentPrivacyOptions() }
                    }
                    .accessibilityHint("Change ad privacy choices")
                }
                settingsItem("privacy") { openURL(Self.privacyURL) }
                settingsItem("terms") { openURL(Self.termsURL) }
                settingsItem("back", action: onBack)
                    .padding(.top, 8)
            }
        }
        .background {
            GeometryReader { geo in
                let leftGap = geo.frame(in: .global).minX
                Rectangle()
                    .fill(appearance.canvas)
                    .padding(.trailing, -36)
                    .padding(.vertical, -12)
                    .padding(.leading, -leftGap)
            }
        }
    }

    private func booleanToggleRow(
        title: String,
        isOn: Bool,
        toggle: @escaping () -> Void,
        accessibilityName: String? = nil
    ) -> some View {
        let box: CGFloat = 22
        return HStack(alignment: .center, spacing: 12) {
            Text(title)
                .font(.custom("HelveticaNeue", size: 34))
                .foregroundStyle(appearance.ink)
            Button(action: toggle) {
                ZStack {
                    Rectangle()
                        .strokeBorder(appearance.ink, lineWidth: 1.5)
                    if isOn {
                        Rectangle()
                            .fill(appearance.ink)
                            .padding(4)
                    }
                }
                .frame(width: box, height: box)
            }
            .buttonStyle(.menuClick)
            .accessibilityLabel(accessibilityName ?? title.capitalized)
            .accessibilityValue(isOn ? "On" : "Off")
        }
    }

    private func settingsItem(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.custom("HelveticaNeue", size: 34))
            .foregroundStyle(appearance.ink)
            .buttonStyle(.menuClick)
            .accessibilityLabel(title)
    }
}

private extension SnakeSpeedSettings {
    func binding(for mode: GameMode) -> Binding<CGFloat> {
        Binding(
            get: { self.speed(for: mode) },
            set: { self.setSpeed($0, for: mode) }
        )
    }

    var universalBinding: Binding<CGFloat> {
        Binding(
            get: { self.daily },
            set: { newValue in
                // Leave per-mode defaults alone until the handle actually moves.
                guard newValue != self.daily else { return }
                self.setAllPlaySpeeds(newValue)
            }
        )
    }
}

/// Color modes. Invert interchanges the field (`#010101`) with the letter ink (white).
@Observable
@MainActor
final class AppAppearance {
    private static let invertKey = "snakespeare.invertColors"

    var invertColors: Bool {
        didSet { UserDefaults.standard.set(invertColors, forKey: Self.invertKey) }
    }

    /// Shared start/pause/game-over settings sheet. Reset when a run begins.
    var settingsMenuPresented = false

    /// Field behind the letters. `#010101`, or white when colors are interchanged.
    var canvas: Color {
        invertColors ? .white : .canvasBlack
    }

    /// Letters, type, and strokes. White, or `#010101` when colors are interchanged.
    var ink: Color {
        invertColors ? .canvasBlack : .white
    }

    init() {
        invertColors = UserDefaults.standard.bool(forKey: Self.invertKey)
    }
}
