//
//  StartScreenOption2.swift
//  Snakespeare
//
//  Copy of option 1 for exploration. Option 1 stays as-is.
//

import SwiftUI

struct StartScreenOption2: View {
    let session: StartScreenSession

    /// Lower ribbon. `nil` is 31% of width, clamped 72…140.
    private let marquee1FontSize: CGFloat? = nil
    /// One track above marquee 1.
    private let marquee2FontSize: CGFloat? = 150
    /// One track above marquee 2.
    private let marquee3FontSize: CGFloat? = 160
    /// One track above marquee 3.
    private let marquee4FontSize: CGFloat? = 170
    /// One track above marquee 4.
    private let marquee5FontSize: CGFloat? = 180
    /// Extra space after the ink extents. Keep small — this is what opens the visual gap.
    private let ribbonClearance: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let marquee1Size = marquee1FontSize ?? Self.defaultMarqueeFontSize(in: geo.size)
            let marquee2Size = marquee2FontSize ?? marquee1Size
            let marquee3Size = marquee3FontSize ?? marquee1Size
            let marquee4Size = marquee4FontSize ?? marquee1Size
            let marquee5Size = marquee5FontSize ?? marquee1Size

            let marquee2Offset = -Self.ribbonOffset(
                lowerSize: marquee1Size,
                upperSize: marquee2Size,
                clearance: ribbonClearance
            )
            let marquee3Offset = marquee2Offset - Self.ribbonOffset(
                lowerSize: marquee2Size,
                upperSize: marquee3Size,
                clearance: ribbonClearance
            )
            let marquee4Offset = marquee3Offset - Self.ribbonOffset(
                lowerSize: marquee3Size,
                upperSize: marquee4Size,
                clearance: ribbonClearance
            )
            let marquee5Offset = marquee4Offset - Self.ribbonOffset(
                lowerSize: marquee4Size,
                upperSize: marquee5Size,
                clearance: ribbonClearance
            )

            ZStack {
                Color.canvasBlack
                    .ignoresSafeArea()

                StartScreenGrid()
                    .ignoresSafeArea()

                if !session.isShowingRulesDetail {
                    CurvedTitleMarquee(
                        layers: [
                            MarqueeLayer(verticalOffset: marquee5Offset, fontSize: marquee5FontSize),
                            MarqueeLayer(verticalOffset: marquee4Offset, fontSize: marquee4FontSize),
                            MarqueeLayer(verticalOffset: marquee3Offset, fontSize: marquee3FontSize),
                            MarqueeLayer(verticalOffset: marquee2Offset, fontSize: marquee2FontSize),
                            MarqueeLayer(verticalOffset: 0, fontSize: marquee1FontSize),
                        ],
                        isPaused: session.marqueePaused
                    )
                    .ignoresSafeArea()
                }

                VStack {
                    Spacer()
                    StartScreenMenu(session: session)
                }
            }
        }
    }
}

private extension StartScreenOption2 {
    static func defaultMarqueeFontSize(in size: CGSize) -> CGFloat {
        max(min(size.width * 0.31, 140), 72)
    }

    static func ribbonOffset(lowerSize: CGFloat, upperSize: CGFloat, clearance: CGFloat) -> CGFloat {
        0.40 * lowerSize + 0.42 * upperSize + clearance
    }
}
