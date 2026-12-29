import SwiftUI

/// Where the fold of an open iPhone Duo crosses a view, if it does — or, on
/// an iPad held on its side, the middle the screen is parted at instead.
///
/// Read from the system's own answer to the question — the `division` reserved
/// region iOS 27.1 publishes "where content should split into separate
/// regions, such as at the fold of a hinge" — rather than from a screen size,
/// so nothing here knows the Duo's dimensions, and an iPhone, which publishes
/// no division, never sees one. Read with the inactive regions too: the
/// design parts its screens at the fold whether the Duo is opened flat or
/// held half open like a book, and a list beside its event reads as well
/// either way.
///
/// An iPad has no fold, and is parted the same way wherever a screen is
/// wider than it is tall and has room for two of a phone's width — see
/// ``init(parting:)`` — so a list and its event, Me and the Passport stand
/// side by side there as they do on the open Duo, by the same code.
///
/// A fold that runs top to bottom (`axis == .vertical`, the Duo open on its
/// side) puts two halves side by side, which is where a list and its event,
/// the Me cards' two columns and the Passport's two pages go. One that runs
/// across (the Duo turned upright) stacks them, which only the Me tab lays
/// out against. An iPad's only ever runs top to bottom.
nonisolated struct Fold: Equatable, Sendable {
    /// The strip content keeps out of, in the view's own coordinates —
    /// the crease and the margins the system keeps around it for anything a
    /// finger would have to land on.
    var frame: CGRect
    /// Which way the crease runs.
    var axis: Axis

    /// How narrow a half may be and still be laid out as one. A view smaller
    /// than the screen — a sheet, a popover — is crossed by the fold off
    /// centre or not at all, and parting it into a sliver and the rest would
    /// help nobody.
    static let leastHalf: CGFloat = 240

    /// How wide each half of an iPad's screen has to be for the screen to be
    /// parted down its middle: about the narrowest iPhone's width, which is
    /// what a list and an event page are laid out for. Every iPad held on its
    /// side leaves more (566 points on an iPad mini); a window narrowed
    /// beside another app's leaves less, and stays whole.
    static let leastWindowHalf: CGFloat = 375

    /// How a screen with no fold is parted where it is wide enough — see
    /// ``crossing(_:parting:)``.
    enum Parting: Sendable {
        /// Down the middle: an iPad held on its side (``init(parting:)``).
        case middle
        /// Down the middle held upright too, for short cards that stand two
        /// and two: Me on an iPad (``init(halving:)``).
        case halves
        /// After a list's width, the rest beside it: a Mac's window
        /// (``init(listBeside:)``).
        case list
    }

    /// The width a Mac's window keeps for a list before the event beside
    /// it, as the Mac design draws every list: its rows 440 points wide
    /// between the half's own margins.
    static let macListWidth: CGFloat = 472

    /// How narrow the room beside a Mac's list may be and still be laid out
    /// as an event's page.
    static let leastMacPane: CGFloat = 480

    /// The fold crossing the view `proxy` measures from one edge to the
    /// other, if one does — and where none does, the view parted as
    /// `parting` says wherever it is wide enough: nil parts nothing (an
    /// iPhone).
    static func crossing(_ proxy: GeometryProxy, parting: Parting?) -> Fold? {
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 27.1, *) {
            let bounds = CGRect(origin: .zero, size: proxy.size)
            for region in proxy.reservedRegions(kind: .division, options: .includeInactive) {
                if let fold = Fold(region.frame, in: bounds) { return fold }
            }
        }
        #endif
        switch parting {
        case .middle: return Fold(parting: proxy.size)
        case .halves: return Fold(halving: proxy.size)
        case .list: return Fold(listBeside: proxy.size)
        case nil: return nil
        }
    }

    /// The edge of a list's width (``macListWidth``) in a view of `size`,
    /// where the room beside it leaves at least ``leastMacPane``: a Mac's
    /// window, which keeps its list as wide however wide it is pulled, and
    /// gives the event beside it the rest. A strip of no width, as the
    /// middle of an iPad is (``init(parting:)``).
    init?(listBeside size: CGSize) {
        guard size.width - Self.macListWidth >= Self.leastMacPane else { return nil }
        self.init(frame: CGRect(x: Self.macListWidth, y: 0, width: 0, height: size.height),
                  axis: .vertical)
    }

    /// The middle of a view of `size`, where it is wider than it is tall and
    /// leaves at least ``leastWindowHalf`` either side: an iPad's screen held
    /// on its side, or a window as wide.
    ///
    /// A strip of no width, since there is no crease to keep clear of: the
    /// halves' own margins are the gap between them. The view's own shape
    /// decides rather than the device's orientation, so a sheet — taller
    /// than wide on an iPad, and narrower than two phones — is never parted,
    /// nor a window narrowed beside another app's, and a window in Stage
    /// Manager is parted once it is pulled out wide.
    init?(parting size: CGSize) {
        guard size.width > size.height, size.width / 2 >= Self.leastWindowHalf else { return nil }
        self.init(frame: CGRect(x: size.width / 2, y: 0, width: 0, height: size.height),
                  axis: .vertical)
    }

    /// How wide a view has to be for ``init(halving:)``: an iPad mini held
    /// upright, whose halves are three points short of ``leastWindowHalf``.
    static let leastHalvedWidth: CGFloat = 744

    /// The middle of a view of `size` whichever way it is held, where it is as
    /// wide as the narrowest iPad's screen.
    init?(halving size: CGSize) {
        guard size.width >= Self.leastHalvedWidth else { return nil }
        self.init(frame: CGRect(x: size.width / 2, y: 0, width: 0, height: size.height), axis: .vertical)
    }

    /// The fold `frame` makes of a view of `bounds`, if it parts it into two
    /// halves of a usable size.
    init?(_ frame: CGRect, in bounds: CGRect) {
        if frame.height > frame.width {
            // Running top to bottom, it has to reach both edges to part the
            // view, and leave room on either side of it.
            guard frame.minY <= bounds.minY + 1, frame.maxY >= bounds.maxY - 1,
                  frame.minX - bounds.minX >= Self.leastHalf,
                  bounds.maxX - frame.maxX >= Self.leastHalf
            else { return nil }
            self.init(frame: frame, axis: .vertical)
        } else {
            guard frame.minX <= bounds.minX + 1, frame.maxX >= bounds.maxX - 1,
                  frame.minY - bounds.minY >= Self.leastHalf,
                  bounds.maxY - frame.maxY >= Self.leastHalf
            else { return nil }
            self.init(frame: frame, axis: .horizontal)
        }
    }

    init(frame: CGRect, axis: Axis) {
        self.frame = frame
        self.axis = axis
    }
}

extension View {
    /// Keeps `fold` up to date with the fold crossing this view — nil while
    /// none does. On an iPad, the middle of the view wherever it is wide
    /// enough to be parted there (``Fold/init(parting:)``).
    ///
    /// With animations off: a fold comes and goes as the Duo opens, folds
    /// and turns, and as an iPad turns, which the system animates, and what
    /// the screen does about it — a sheet put away as its event moves into a
    /// half, or brought up as the half goes — happens at once rather than as
    /// a second animation after the system's. Seen sliding away on the opened
    /// screen, the sheet read as the event being closed and opened again.
    ///
    /// Measured as if the keyboard were not up. A view makes room for the
    /// keyboard by growing shorter, and an iPad held upright with the
    /// keyboard taking a third of its height is left with a view wider than
    /// it is tall — parted as if on its side the moment a search field or a
    /// ticket's note was tapped, which put the event's sheet away with the
    /// ticket being written in it.
    ///
    /// `parting` is how the screen is parted where it has no fold and is
    /// wide enough: down the middle on an iPad, and on a Mac as the screen
    /// asks — a list keeps its width with the event beside it (`.list`),
    /// while the Me tab and the Passport part down the middle as on an iPad.
    /// An iPad takes `.halves` as asked, parted upright as well, which a Mac
    /// takes as `.middle`.
    func readingFold(into fold: Binding<Fold?>, parting: Fold.Parting = .middle) -> some View {
        let parting: Fold.Parting? = switch UIDevice.current.userInterfaceIdiom {
        case .pad: parting == .halves ? .halves : .middle
        case .mac: parting == .halves ? .middle : parting
        default: nil
        }
        return background {
            // Read inside what reaches under the keyboard: from outside it,
            // the view is still as tall as the keyboard leaves it.
            Color.clear
                .onGeometryChange(for: Fold?.self) {
                    Fold.crossing($0, parting: parting)
                } action: { new in
                    withTransaction(\.disablesAnimations, true) { fold.wrappedValue = new }
                }
                .ignoresSafeArea(.keyboard)
        }
    }
}

extension View {
    /// Keeps `isOpening` true while an iPhone Duo opens: from the moment its
    /// hinge leaves closed, on a screen with no fold, until the screen it
    /// opens onto says where its fold is — or the hinge closes again, or a
    /// few seconds go by with neither.
    ///
    /// The fold is published only once the opened screen is laid out, well
    /// over a second after the hinge starts to move, and a sheet still up by
    /// then is drawn on the opened screen first — a form sheet in the middle
    /// of it, put away a moment later as its event took the half beside the
    /// list. A sheet that is to become a half is put away while this is true
    /// instead, as the Duo starts to open.
    func readingDuoOpening(into isOpening: Binding<Bool>, fold: Fold?) -> some View {
        modifier(DuoOpening(isOpening: isOpening, fold: fold))
    }
}

private struct DuoOpening: ViewModifier {
    @Binding var isOpening: Bool
    let fold: Fold?

    /// How long an opening is waited out without a fold: the Duo opened
    /// part of the way and held there, or a screen that publishes none.
    private static let patience: Duration = .seconds(3)

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        content
        #else
        if #available(iOS 27.1, *) {
            content
                .onHingeChange { old, new in
                    guard let hinge = new.hinge else { return }
                    if hinge.status == .closed {
                        isOpening = false
                    } else if old.hinge?.status == .closed, fold == nil {
                        isOpening = true
                    }
                }
                .onChange(of: fold) { _, fold in
                    if fold != nil { isOpening = false }
                }
                .task(id: isOpening) {
                    guard isOpening else { return }
                    try? await Task.sleep(for: Self.patience)
                    if !Task.isCancelled { isOpening = false }
                }
        } else {
            content
        }
        #endif
    }
}

/// Two views either side of a fold that runs top to bottom: the **last** in
/// the half before it, the one before that in the half after, and nothing in
/// the strip between. With no fold the last takes the whole of the room and
/// the other none, so a view can stay last through a fold opening and closing
/// without losing its state.
///
/// Last, because a navigation bar over two scroll views follows only one of
/// them — the last laid out — and on the Duo's rail the title over the screen
/// shrinks away as that one scrolls, taking the top of everything under the
/// bar with it. The half before the fold is the one the title stands over,
/// so it is the one the bar follows; the half after keeps clear of the bar
/// (``View/standingAfterTheFold()``), or scrolling one half moved the other.
///
/// Leading and trailing, rather than left and right: the system mirrors a
/// reserved region's frame for a right-to-left language, and a `Layout`'s
/// placements are mirrored with it.
struct FoldSplitLayout: Layout {
    /// Where the fold crosses, in the coordinates of the view laid out — see
    /// ``Fold/crossing(_:)``. Nil, or a fold running across, lays out one view.
    var fold: Fold?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let last = subviews.last else { return }
        let others = subviews.dropLast()
        guard let fold, fold.axis == .vertical, let after = others.last else {
            last.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
            for other in others {
                other.place(at: bounds.origin, proposal: .zero)
            }
            return
        }
        last.place(at: bounds.origin,
                   proposal: ProposedViewSize(width: max(0, fold.frame.minX), height: bounds.height))
        after.place(at: CGPoint(x: bounds.minX + fold.frame.maxX, y: bounds.minY),
                    proposal: ProposedViewSize(width: max(0, bounds.width - fold.frame.maxX),
                                               height: bounds.height))
    }
}

extension View {
    /// Lets a half's cards cast their shadows as far as the crease. A scroll
    /// view clips what it holds to its frame, and a half's frame ends at the
    /// strip around the fold, closer to its cards than their shadows reach:
    /// cut there, a shadow ended in a hard grey edge beside the crease.
    func castingShadowsToTheFold() -> some View {
        scrollClipDisabled()
    }

    /// Keeps the half after the fold still while the title over the half
    /// before it moves — see ``FoldSplitLayout``.
    ///
    /// On the Duo's rail, where the bar holds only the title over the half
    /// before the fold (the status bar and the buttons are in the rail), the
    /// half after runs from the top of the screen, its head level with the
    /// title as the boards draw it, and stays there whatever the title does.
    ///
    /// On an iPad the bar keeps the tab bar and the buttons, over both
    /// halves, so the half after stays under it — but under the bar at its
    /// deepest: held at the large title's depth as the list scrolls it away,
    /// rather than following the bar up. Followed, the event beside My
    /// Events slid up some seventy points as the list began to scroll.
    ///
    /// `underTheBar` holds it under the bar that way on the Duo's rail too,
    /// for a screen whose bar carries something across both halves — the
    /// Passport's year chips, and the one blur under them.
    ///
    /// On a Mac the bar stands still, and the half after — or any column
    /// after the first — only gives up its edge under the bar.
    func standingAfterTheFold(underTheBar: Bool = false) -> some View {
        modifier(AfterTheFold(underTheBar: underTheBar))
    }
}

private struct AfterTheFold: ViewModifier {
    @Environment(\.verticalBarEdge) private var barEdge
    let underTheBar: Bool
    /// How far down the bar reaches over the half, as it stands.
    @State private var barDepth: CGFloat = 0
    /// The deepest the bar has settled at while the half has stood — the
    /// large title's depth, once it has been drawn — which the half is held
    /// under on an iPad. Only once settled: as a screen first comes up, its
    /// bar is laid out deeper for a frame or two (221 points, settling at
    /// 157, beside My Events), and held there the half stood far below its
    /// list's head.
    @State private var heldDepth: CGFloat?

    /// From the top of the screen to the head of the half, the title's own
    /// margin.
    static let top: CGFloat = 16
    /// How long the bar's depth has to stay put to have settled.
    static let settling: Duration = .milliseconds(300)

    func body(content: Content) -> some View {
        if isMac {
            // A Mac's title stands still over the half before the fold — see
            // ``SwiftUI/View/largeTitleOnMac(_:subtitle:trailing:)`` — and
            // the half after keeps to its own safe area under the window's
            // toolbar. Without its edge under the bar: on a Mac every scroll
            // view but the one the bar follows drew it at rest, a frosted
            // band across the top of the column with a hard edge under it.
            content
                .scrollEdgeEffectHidden(true, for: .top)
        } else if barEdge != nil, !underTheBar {
            content
                .safeAreaPadding(.top, Self.top)
                .ignoresSafeArea(.container, edges: .top)
                // The bar's soft edge is as tall as the bar, and would lie
                // over the head of the half at rest.
                .scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
                .safeAreaPadding(.top, heldDepth ?? barDepth)
                .ignoresSafeArea(.container, edges: .top)
                // Read outside, where the half runs up under the bar, so the
                // inset is the bar's as it stands.
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { barDepth = $0 }
                .task(id: barDepth) {
                    try? await Task.sleep(for: Self.settling)
                    guard !Task.isCancelled else { return }
                    heldDepth = max(heldDepth ?? 0, barDepth)
                }
        }
    }
}

extension EnvironmentValues {
    /// The edge the system keeps its vertical bar on — the iPhone Duo's rail,
    /// which takes the tab bar and a screen's bar buttons — or nil where it
    /// keeps none. Read through here rather than as `toolbarVerticalEdge`,
    /// which iOS 26 does not have.
    var verticalBarEdge: HorizontalEdge? {
        #if targetEnvironment(macCatalyst)
        nil
        #else
        if #available(iOS 27.1, *) { toolbarVerticalEdge } else { nil }
        #endif
    }
}
