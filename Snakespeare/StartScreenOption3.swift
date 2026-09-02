//
//  StartScreenOption3.swift
//  Snakespeare
//
//  Third launch layout — change this file; option 1 stays as-is.
//  Flip `StartScreenVariant.current` to `.option3` to preview.
//

import SwiftUI

struct StartScreenOption3: View {
    let session: StartScreenSession

    var body: some View {
        ZStack {
            Color.canvasBlack
                .ignoresSafeArea()

            StartScreenGrid()
                .ignoresSafeArea()

            VStack {
                Spacer()
                StartScreenMenu(session: session)
            }
        }
    }
}
