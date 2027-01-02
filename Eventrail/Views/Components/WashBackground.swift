import SwiftUI

/// What every page sits on: a soft blue at the head of the screen, gone by the
/// middle of it into a plain gray-white. One colour and no other, so the ones
/// on a page are its flyers' and its statuses'.
struct WashBackground: View {
    /// The screen this wash is a piece of, where a screen parted at the fold
    /// draws one in each half — see ``EnvironmentValues/washCanvas``.
    @Environment(\.washCanvas) private var canvas

    var body: some View {
        GeometryReader { proxy in
            if let canvas {
                // One piece of a wider picture, which shows its own part of it
                // and no more.
                let own = proxy.frame(in: .global)
                let picture = canvas.offsetBy(dx: -own.minX, dy: -own.minY)
                ZStack(alignment: .topLeading) {
                    Color.washBase
                    Self.wash(in: picture.size)
                        .frame(width: picture.width, height: picture.height)
                        .offset(x: picture.minX, y: picture.minY)
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .clipped()
            } else {
                ZStack {
                    Color.washBase
                    Self.wash(in: proxy.size)
                }
            }
        }
        .ignoresSafeArea()
        // Something to look at, never to touch. A piece of a wider picture
        // keeps the picture's whole frame for hit-testing however it is
        // clipped, so the list beside an open iPhone Duo's fold — laid out
        // over the event beside it — took every touch meant for the event.
        .allowsHitTesting(false)
    }

    /// Widest over the middle, so the head of the screen is not a flat band of
    /// it, and running under the large title and no further than the first rows.
    private static func wash(in size: CGSize) -> some View {
        EllipticalGradient(
            stops: [.init(color: .washOne, location: 0), .init(color: .washOne.opacity(0), location: 1)],
            center: .center
        )
        .frame(width: size.width * 2.6, height: min(size.height, 1100) * 0.92)
        .position(x: size.width * 0.5, y: 0)
    }
}

extension EnvironmentValues {
    /// The whole screen, in global coordinates, where a screen is drawn as
    /// halves either side of the iPhone Duo's fold and each half draws its own
    /// wash — set by ``View/eventPane(_:)``. Nil everywhere else,
    /// where a wash is drawn to its own frame.
    ///
    /// A sheet presented from inside a parted screen inherits it, and a wash
    /// drawn in that sheet would be the middle of the screen's picture rather
    /// than its own. None does today — every list's sheets hang outside its
    /// ``View/eventPane(_:)``, and the page's own draw no wash — but one that
    /// does should set it back to nil.
    @Entry var washCanvas: CGRect?
}

extension View {
    /// Places content over the wash, letting it run under the bars.
    func washBackground() -> some View {
        background(WashBackground())
    }

    /// The design's panel, in a soft-cornered rectangle: a veil of white over
    /// the wash and a hairline round it — what its Liquid Glass showed in
    /// front of the wash, drawn without the glass.
    ///
    /// Every card, row and pill on a page is drawn this way; glass is kept
    /// for the controls that float over a page (``glassBackground(in:interactive:tint:)``).
    /// Glass is drawn afresh in every frame it moves in, and a row is never
    /// still while its list scrolls. Measured on My Events in the iPad
    /// simulator with seven hundred events, rows in glass — or with a glass
    /// pill on them — dropped about one frame in six and kept the main thread
    /// a fifth busier; the same rows in flat colour dropped almost none, and
    /// the hairline cost too little to tell apart. A blur or a shadow under
    /// the panel cost nearly as much as the glass, so there is neither.
    ///
    /// `tint` washes the panel in a colour of its own — what the timeline
    /// card wears while its event is under way.
    func panel(cornerRadius: CGFloat = 26, tint: Color? = nil) -> some View {
        background(PanelBackground(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                                   tint: tint))
    }

    /// One row of a card whose rows are a list's own, so that each can be
    /// swiped: the piece of ``panel(cornerRadius:tint:)`` it stands on, with
    /// the card's corners and rim only where the card has them, and a line over
    /// every row but the first.
    func panelRow(isFirst: Bool, isLast: Bool, cornerRadius: CGFloat = 22) -> some View {
        background {
            PanelBackground(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), tint: nil)
                .padding(.top, isFirst ? 0 : -2 * cornerRadius)
                .padding(.bottom, isLast ? 0 : -2 * cornerRadius)
                .clipped()
        }
        .overlay(alignment: .top) {
            if !isFirst { Divider().padding(.leading, 16) }
        }
    }

    /// A pill drawn as ``panel(cornerRadius:tint:)`` draws a card.
    func capsulePanel() -> some View {
        background(PanelBackground(shape: Capsule(), tint: nil))
    }

    /// A round button drawn as ``panel(cornerRadius:tint:)`` draws a card.
    func circlePanel() -> some View {
        background(PanelBackground(shape: Circle(), tint: nil))
    }

    /// A pill of Liquid Glass, for a control that floats over a page — the
    /// capsule at the foot of a list, the Passport's year chips.
    func glassCapsule(interactive: Bool = false) -> some View {
        glassBackground(in: .capsule, interactive: interactive)
    }

    /// A round button of Liquid Glass, for a close or back button over a page.
    func glassCircle(interactive: Bool = false) -> some View {
        glassBackground(in: .circle, interactive: interactive)
    }

    /// The one place Liquid Glass is applied.
    ///
    /// visionOS renders app content on its own glass substrate and does not
    /// offer `glassEffect`, so panels fall back to the system material there.
    ///
    /// `tint` colours the glass itself rather than laying a colour over it —
    /// what a refresh notice that failed wears, so the glass says so before a
    /// word of it is read.
    @ViewBuilder
    func glassBackground(in shape: some Shape, interactive: Bool = false,
                         tint: Color? = nil) -> some View {
        #if os(visionOS)
        background(.regularMaterial, in: shape)
        #else
        glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        #endif
    }
}

/// What ``View/panel(cornerRadius:tint:)`` and its pill and circle draw
/// behind their content.
private struct PanelBackground<S: InsettableShape>: View {
    let shape: S
    let tint: Color?

    var body: some View {
        shape.fill(Color.panelFill)
            .overlay {
                if let tint { shape.fill(tint) }
            }
            .overlay(shape.strokeBorder(Color.panelRim, lineWidth: 1))
    }
}

#Preview {
    WashBackground()
}
