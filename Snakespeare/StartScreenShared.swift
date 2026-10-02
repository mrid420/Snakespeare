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

/// Actions and menu state for the launch screen.
struct StartScreenSession {
    let isPro: Bool
    var showModes: Binding<Bool>
    var showSettings: Binding<Bool>
    var showScore: Binding<Bool>
    var tutorialMenu: Binding<TutorialMenu>
    /// True when an overlay covers the start screen — marquees should freeze.
    /// Settings stays live so the title ribbon keeps moving behind the slider.
    var marqueePaused: Bool = false
    let onPlay: (GameMode) -> Void
    let onTutorial: (GameMode) -> Void
    let onGoPro: () -> Void

    var showingSubmenu: Bool {
        showModes.wrappedValue
            || showSettings.wrappedValue
            || showScore.wrappedValue
            || tutorialMenu.wrappedValue != .closed
    }

    var isShowingRulesDetail: Bool {
        if case .rulesDetail = tutorialMenu.wrappedValue { return true }
        return false
    }

    var hidesStartArt: Bool {
        showScore.wrappedValue || isShowingRulesDetail
    }
}

/// Same graph-paper dots as the playfield.
struct StartScreenGrid: View {
    @Environment(AppAppearance.self) private var appearance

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
            context.fill(path, with: .color(appearance.ink.opacity(0.32)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Bottom-left play / score / tutorial / settings / go pro column.
struct StartScreenMenu: View {
    let session: StartScreenSession

    @Environment(AppAppearance.self) private var appearance

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                if session.showSettings.wrappedValue {
                    SettingsMenuColumn(
                        onBack: { session.showSettings.wrappedValue = false }
                    )
                } else if session.showModes.wrappedValue {
                    menuItem("daily") { session.onPlay(.dailyWord) }
                    menuItem("classic") { session.onPlay(.classic) }
                    menuItem("time attack") { session.onPlay(.timeAttack) }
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
                        menuItem("classic") { session.onTutorial(.classic) }
                        menuItem("time attack") { session.onTutorial(.timeAttack) }
                        menuItem("back") { session.tutorialMenu.wrappedValue = .kinds }
                            .padding(.top, 8)
                    case .rules:
                        menuItem("daily") { session.tutorialMenu.wrappedValue = .rulesDetail(.dailyWord) }
                        menuItem("classic") { session.tutorialMenu.wrappedValue = .rulesDetail(.classic) }
                        menuItem("time attack") { session.tutorialMenu.wrappedValue = .rulesDetail(.timeAttack) }
                        menuItem("back") { session.tutorialMenu.wrappedValue = .kinds }
                            .padding(.top, 8)
                    case .rulesDetail(let mode):
                        rulesCopy(for: mode)
                        menuItem("back") { session.tutorialMenu.wrappedValue = .rules }
                            .padding(.top, 8)
                    case .closed:
                        menuItem("play") { session.showModes.wrappedValue = true }
                        menuItem("score") { session.showScore.wrappedValue = true }
                        menuItem("tutorial") { session.tutorialMenu.wrappedValue = .kinds }
                        menuItem("settings") { session.showSettings.wrappedValue = true }
                        menuItem(session.isPro ? "pro" : "go pro", action: session.onGoPro)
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
            .font(.custom("HelveticaNeue", size: 34))
            .foregroundStyle(appearance.ink)
            .buttonStyle(.menuClick)
            .accessibilityLabel(title)
    }

    private func rulesCopy(for mode: GameMode) -> some View {
        ScrollView(showsIndicators: false) {
            rulesBody(for: mode)
                .foregroundStyle(appearance.ink.opacity(0.92))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 520)
        .padding(.trailing, 36)
        .accessibilityLabel(Self.rulesText(for: mode))
    }

    private func rulesBody(for mode: GameMode) -> Text {
        switch mode {
        case .dailyWord:
            Self.dailyRulesText()
        case .timeAttack, .classic:
            Text(Self.rulesText(for: mode))
                .font(Self.rulesRegular)
        }
    }

    private static let rulesRegular = Font.custom("HelveticaNeue", size: 26)
    private static let rulesBold = Font.custom("HelveticaNeue-Bold", size: 26)

    private static func dailyRulesText() -> Text {
        Text("One word, once a day").font(rulesBold)
            + Text(".\nEat the letters to spell it.\nRetries keep your best score; a win locks it for the day.\n\nScore:\n").font(rulesRegular)
            + Text("+10").font(rulesBold)
            + Text(" per correct letter, ").font(rulesRegular)
            + Text("±3").font(rulesBold)
            + Text(" for ").font(rulesRegular)
            + Text("3-in-a-row").font(rulesBold)
            + Text(" streaks\n\n").font(rulesRegular)
            + Text("-3").font(rulesBold)
            + Text(" per hint or purge\n\n").font(rulesRegular)
            + Text("Clean win (No hints, No purges)").font(rulesBold)
            + Text(": bonus of half your word's score").font(rulesRegular)
    }

    private static func rulesText(for mode: GameMode) -> String {
        switch mode {
        case .dailyWord:
            """
            One word, once a day.
            Eat the letters to spell it.
            Retries keep your best score; a win locks it for the day.

            Score:
            +10 per correct letter, ±3 for 3-in-a-row streaks

            -3 per hint or purge

            Clean win (No hints, No purges): bonus of half your word's score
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
