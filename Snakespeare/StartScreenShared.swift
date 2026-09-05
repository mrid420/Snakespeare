//
//  StartScreenShared.swift
//  Snakespeare
//

import SwiftUI

enum TutorialMenu: Equatable {
    case closed
    case kinds
    case howToPlay
    case rules
    case rulesDetail(GameMode)
}

/// Actions and menu state shared by every start-screen option.
struct StartScreenSession {
    let isPro: Bool
    var showModes: Binding<Bool>
    var tutorialMenu: Binding<TutorialMenu>
    /// True when an overlay covers the start screen — marquees should freeze.
    var marqueePaused: Bool = false
    let onPlay: (GameMode) -> Void
    let onTutorial: (GameMode) -> Void
    let onSettings: () -> Void
    let onScore: () -> Void
    let onGoPro: () -> Void

    var showingSubmenu: Bool {
        showModes.wrappedValue || tutorialMenu.wrappedValue != .closed
    }

    var isShowingRulesDetail: Bool {
        if case .rulesDetail = tutorialMenu.wrappedValue { return true }
        return false
    }
}

/// Same graph-paper dots as the playfield.
struct StartScreenGrid: View {
    private let spacing: CGFloat = 52
    private let radius: CGFloat = 1.15

    var body: some View {
        Canvas { context, size in
            let startX: CGFloat = -spacing
            let startY: CGFloat = -spacing
            var path = Path()
            var y = startY
            var row = Int((startY / spacing).rounded(.down))
            while y <= size.height + spacing {
                let rowOffset = row.isMultiple(of: 2) ? 0 : spacing / 2
                var x = startX + rowOffset
                while x <= size.width + spacing {
                    path.addEllipse(
                        in: CGRect(
                            x: x - radius,
                            y: y - radius,
                            width: radius * 2,
                            height: radius * 2
                        )
                    )
                    x += spacing
                }
                y += spacing
                row += 1
            }
            context.fill(path, with: .color(Color(white: 0.32)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Bottom-left play / tutorial / settings / score / go pro column.
struct StartScreenMenu: View {
    let session: StartScreenSession

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                if session.showModes.wrappedValue {
                    menuItem("daily") { session.onPlay(.dailyWord) }
                    menuItem("time attack") { session.onPlay(.timeAttack) }
                    menuItem("classic") { session.onPlay(.classic) }
                    menuItem("back") { session.showModes.wrappedValue = false }
                        .padding(.top, 8)
                } else {
                    switch session.tutorialMenu.wrappedValue {
                    case .kinds:
                        menuItem("how to play") { session.tutorialMenu.wrappedValue = .howToPlay }
                        menuItem("rules & scores") { session.tutorialMenu.wrappedValue = .rules }
                        menuItem("back") { session.tutorialMenu.wrappedValue = .closed }
                            .padding(.top, 8)
                    case .howToPlay:
                        menuItem("daily") { session.onTutorial(.dailyWord) }
                        menuItem("time attack") { session.onTutorial(.timeAttack) }
                        menuItem("classic") { session.onTutorial(.classic) }
                        menuItem("back") { session.tutorialMenu.wrappedValue = .kinds }
                            .padding(.top, 8)
                    case .rules:
                        menuItem("daily") { session.tutorialMenu.wrappedValue = .rulesDetail(.dailyWord) }
                        menuItem("time attack") { session.tutorialMenu.wrappedValue = .rulesDetail(.timeAttack) }
                        menuItem("classic") { session.tutorialMenu.wrappedValue = .rulesDetail(.classic) }
                        menuItem("back") { session.tutorialMenu.wrappedValue = .kinds }
                            .padding(.top, 8)
                    case .rulesDetail(let mode):
                        rulesCopy(for: mode)
                        menuItem("back") { session.tutorialMenu.wrappedValue = .rules }
                            .padding(.top, 8)
                    case .closed:
                        menuItem("play") { session.showModes.wrappedValue = true }
                        menuItem("tutorial") { session.tutorialMenu.wrappedValue = .kinds }
                        menuItem("settings", action: session.onSettings)
                        menuItem("score", action: session.onScore)
                        if !session.isPro {
                            menuItem("go pro", action: session.onGoPro)
                        }
                    }
                }
            }
            Spacer()
        }
        .padding(.leading, 24)
        .padding(.bottom, 40)
        .animation(nil, value: session.showingSubmenu)
    }

    private func menuItem(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 34, weight: .regular))
            .foregroundStyle(.white)
            .buttonStyle(.plain)
            .accessibilityLabel(title)
    }

    private func rulesCopy(for mode: GameMode) -> some View {
        ScrollView(showsIndicators: false) {
            Text(Self.rulesText(for: mode))
                .font(.custom("HelveticaNeue", size: 26))
                .foregroundStyle(.white.opacity(0.92))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 520)
        .padding(.trailing, 36)
        .accessibilityLabel(Self.rulesText(for: mode))
    }

    private static func rulesText(for mode: GameMode) -> String {
        switch mode {
        case .dailyWord:
            """
            One word, once a day. Eat the right letters in order to spell it, only your first real attempt of the day counts.

            Scoring:

            +10 for each correct letter
            3 correct letters in a row: +3 bonus
            3 wrong letters in a row: −3 penalty
            Each hint: −3
            Each purge: −3
            Clean win (no hints, no purges): bonus of half your word's base score
            """
        case .timeAttack:
            """
            Land 3 words before the clock hits zero to win.

            Scoring:

            +10 for each word you spell
            +20 bonus if you win (3 words before time's up)
            Hints cost −3 each.
            """
        case .classic:
            """
            Collect every letter on the board without dying. Touching your own body or the edge of the arena ends the run.

            Scoring: Clear the board for 50 points. Die before finishing, and you score 0.
            """
        }
    }
}
