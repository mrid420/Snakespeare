//
//  StartScreenShared.swift
//  Snakespeare
//

import SwiftUI

/// Actions and menu state shared by every start-screen option.
struct StartScreenSession {
    let isPro: Bool
    var showModes: Binding<Bool>
    var showTutorialModes: Binding<Bool>
    /// True when an overlay covers the start screen — marquees should freeze.
    var marqueePaused: Bool = false
    let onPlay: (GameMode) -> Void
    let onTutorial: (GameMode) -> Void
    let onSettings: () -> Void
    let onScore: () -> Void
    let onGoPro: () -> Void

    var showingSubmenu: Bool {
        showModes.wrappedValue || showTutorialModes.wrappedValue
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
                } else if session.showTutorialModes.wrappedValue {
                    menuItem("daily") { session.onTutorial(.dailyWord) }
                    menuItem("time attack") { session.onTutorial(.timeAttack) }
                    menuItem("classic") { session.onTutorial(.classic) }
                    menuItem("back") { session.showTutorialModes.wrappedValue = false }
                        .padding(.top, 8)
                } else {
                    menuItem("play") { session.showModes.wrappedValue = true }
                    menuItem("tutorial") { session.showTutorialModes.wrappedValue = true }
                    menuItem("settings", action: session.onSettings)
                    menuItem("score", action: session.onScore)
                    if !session.isPro {
                        menuItem("go pro", action: session.onGoPro)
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
}
