//
//  StartScreenOption1.swift
//  Snakespeare
//
//  Current launch design: dotted field, curved marquee, bottom-left menu.
//

import SwiftUI

struct StartScreenOption1: View {
    let session: StartScreenSession

    var body: some View {
        ZStack {
            Color.canvasBlack
                .ignoresSafeArea()

            StartScreenGrid()
                .ignoresSafeArea()

            if !session.isShowingRulesDetail {
                CurvedTitleMarquee(isPaused: session.marqueePaused)
                    .ignoresSafeArea()
            }

            VStack {
                Spacer()
                StartScreenMenu(session: session)
            }
        }
    }
}
