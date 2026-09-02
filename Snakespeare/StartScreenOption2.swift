//
//  StartScreenOption2.swift
//  Snakespeare
//
//  Second launch layout — change this file; option 1 stays as-is.
//  Flip `StartScreenVariant.current` to `.option2` to preview.
//

import SwiftUI

struct StartScreenOption2: View {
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
