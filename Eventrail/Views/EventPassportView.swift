import Charts
import MapKit
import SwiftUI

/// The way onto the Passport from the Me tab.
///
/// A case of its own rather than a third ``MeList``: that enum answers "which
/// of the two cards was opened in full", and the Passport is not one of the
/// lists those cards sample.
nonisolated enum PassportLink: Hashable {
    case passport
}

/// Which ranked list the reader asked to see the whole of.
///
/// Carries the scope with it so the full list is the same slice the card
/// sampled — a See All that quietly reverted to All Time would be answering a
/// different question from the one the reader was looking at.
nonisolated enum PassportRanking: Hashable, Identifiable {
    case performers(PassportScope)
    case venues(PassportScope)

    var id: Self { self }

    var isPerformers: Bool {
        if case .performers = self { return true }
        return false
    }

    var scope: PassportScope {
        switch self {
        case .performers(let scope), .venues(let scope): scope
        }
    }

    var title: LocalizedStringKey { isPerformers ? "Top Performers" : "Top Venues" }

    func rows(of stats: PassportStats) -> [PassportStats.Ranking] {
        isPerformers ? stats.topPerformers : stats.topVenues
    }
}

/// Which end of the library the reader asked to see the whole of from.
///
/// Both ends open every timed event, from their own end, as Highest and
/// Lowest Price open every ticket: a See All that stopped at five would be
/// the one on the screen that did not show all.
///
/// A sheet rather than a pushed screen, and rather than the run of rows the
/// card used to unfold in place: growing the card pushed everything under it
/// off screen while the reader was reading it.
nonisolated enum PassportExtreme: Identifiable, Hashable {
    case shortest
    case longest

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .shortest: "Shortest Event"
        case .longest: "Longest Event"
        }
    }

    func spans(of stats: PassportStats) -> [PassportStats.Span] {
        switch self {
        case .shortest: stats.spans
        case .longest: stats.spans.reversed()
        }
    }
}

/// The reader's own record of where they have been: a map of the country with
/// every hall they have stood in, and what the library adds up to around it.
///
/// Everything here is read off the library's own past — what was attended
/// in it (``EventStore/hasAttended(_:)``), and the lotteries over all of it —
/// and nothing on this screen asks Eventernote anything. The songs heard are
/// on the playlists that past links to, read from Apple Music. What the
/// reader wrote themselves — the lotteries and the prices — says what it was
/// counted out of rather than presenting a part-filled column as a total.
///
/// One scrolling page with the year filter kept at the top of it, because the
/// filter governs every card below: a chip that scrolled away would leave the
/// reader looking at 2019's numbers with nothing on screen saying so.
struct EventPassportView: View {
    @Environment(EventStore.self) private var store
    /// Declared to be drawn again as the day turns — see ``EnvironmentValues/today``.
    @Environment(\.today) private var today

    @State private var scope: PassportScope = .allTime
    /// Where each hall stands, as far as anything has looked up.
    ///
    /// Held rather than read in `body`: the lookup walks every kept answer, and
    /// a redraw per scroll frame would walk it per frame.
    @State private var placings: [Event.ID: VenuePlaces.Placing] = [:]
    /// Which end of the library has its whole list open, if either.
    @State private var openExtreme: PassportExtreme?
    /// Which ranked list has its whole list open, if either.
    @State private var openRanking: PassportRanking?
    /// Where the map is open in full, if it is.
    @State private var openMap: PassportMapOpening?
    /// The 47 prefectures, while they are open.
    @State private var openPrefectures: PassportPrefecturesOpening?
    /// The lottery card's list open, if one is, and the spending card's, and
    /// the class that card's chips read its dearest and cheapest over — held
    /// here rather than on the cards, which are made again as the Duo opens
    /// and folds and its one page becomes two.
    @State private var openLotteryList: PassportLotteryCard.LotteryList?
    @State private var openTicketList: PassportSpendingCard.TicketList?
    @State private var seatFilter: String?
    /// How the events card cuts the events up — held here for the reason the
    /// lists are, and so the card drawn as a picture is cut as on screen.
    /// Deliberately not remembered between visits, for the reason
    /// ``PassportScope`` is not.
    @State private var cadence: PassportCadence = .year
    /// The card open as a picture to share, if one is
    /// (``PassportShareSheet``).
    @State private var sharing: PassportCard?
    /// The event whose own sheet is open, if the reader tapped one.
    @State private var openEvent: Event?
    /// What the spending card adds up in, unless the reader picked another on
    /// the card — see ``Currencies/storageKey``.
    @AppStorage(Currencies.storageKey) private var defaultCurrency = Currencies.yen
    /// Whether what applying cost is counted with the tickets — see
    /// ``LotteryCostChip``.
    @AppStorage(TicketSpending.countsLotteryCostKey) private var countsLotteryCost = true
    /// What ``TicketReviewView`` is going through, while it is open.
    @State private var reviewing: TicketReviewList?
    /// The currency picked on the spending card; nil follows Settings.
    /// Deliberately not remembered between visits, for the reason
    /// ``PassportScope`` is not.
    @State private var spendingCurrency: String?
    /// Where an open iPhone Duo's fold crosses the screen — see ``body``.
    @State private var fold: Fold?
    /// How a group and its members are counted — see ``PerformerCounting``.
    @AppStorage(PerformerCounting.storageKey) private var counting = PerformerCounting.groups
    /// Whether Performer Groups is open over the screen, from Top Performers.
    @State private var openGroups: PerformerGroupsOpening?

    /// Whether the Duo is opening onto a screen whose fold is not known yet
    /// — see ``View/readingDuoOpening(into:fold:)``.
    @State private var isOpening = false
    /// Whether the Passport is on screen — not in the Me tab out of sight,
    /// nor under a page pushed over it. A drawer's sheet is held back while
    /// it is not, for the reason an event's is beside a list
    /// (``View/eventPane(_:)``).
    @State private var isShown = false
    /// Whether the screen is two pages either side of a fold down it.
    private var isBook: Bool { fold?.axis == .vertical && !isTriptych }
    /// Whether the cards stand in three columns, as the Mac design draws the
    /// Passport: where the reader went, who and where most with what the
    /// tickets cost, and how the lotteries went. Only on a Mac whose window
    /// is wide enough; its drawers open as sheets there.
    ///
    /// Measured as the answer, not as the width: a width kept in state redrew
    /// the screen, and counted the library again, on every point a window was
    /// dragged through — and on every turn of an iPhone or an iPad, which
    /// never read it.
    @State private var isTriptych = false
    nonisolated private static let leastTriptychWidth: CGFloat = 1100
    /// Where the iPhone Duo keeps its rail, if it does — where the two pages
    /// go without ``barBand``.
    @Environment(\.verticalBarEdge) private var barEdge
    /// How deep the bar and the year chips under it reach over the two pages,
    /// and whether either page has been scrolled in under them — see
    /// ``barBand``.
    @State private var barDepth: CGFloat = 0
    @State private var pagesUnderBar: Set<PassportPage> = []
    /// The drawer open beside the fold, over the Duo's two pages.
    @State private var drawers = PassportDrawers()
    /// The sheets an event opened from here has up over itself — Ticket
    /// Details, the stub — and whether the drawers stood beside the fold as
    /// the first went up: held there until the last is put away. A drawer
    /// going as the Duo folds or opens took the event's sheet opened from it
    /// along, and Ticket Details with it — see ``EventSheetsHold``.
    @State private var sheetsHold = EventSheetsHold()
    @State private var heldBeside: Bool?
    /// Whether a drawer opens beside the fold, as a panel over the second
    /// page: where the screen is two pages, or was as an event opened from
    /// a drawer put a sheet up.
    private var drawersBeside: Bool { heldBeside ?? isBook }
    /// Whether the screen is laid out as two pages: two pages to lay out, and
    /// the drawers beside the fold. A screen parted while an event opened from
    /// a drawer's sheet holds a sheet up stays one page until it is put away.
    private var showsBook: Bool { isBook && drawersBeside }

    /// How much of each ranked list a card shows before sending the rest to a
    /// screen of its own — the same five the Me tab's cards show, for the same
    /// reason.
    private static let cardLimit = 5


    /// Every kept event whose day is over, ticket or not — what the lottery
    /// card is counted over.
    private var past: [Event] { store.library.past }

    /// What the reader went to: the past they held a ticket for.
    private var attended: [Event] { past.filter(store.hasAttended) }

    /// Every figure the cards draw, worked out once for what it is read from.
    ///
    /// Kept between redraws while nothing it is read from moves (see
    /// ``PassportStatsMemo``): the screen is drawn again as its bar settles,
    /// as a page scrolls under it, as the fold is read, as a drawer or a
    /// sheet opens — and each time every figure on every card was worked
    /// out again from the whole library.
    private var stats: PassportStats {
        let past = self.past
        let attended = past.filter(store.hasAttended)
        let currency = currency
        let rates = ExchangeRates.shared.rates
        let groups = store.performerGroups
        let counting = counting
        let countsLotteryCost = countsLotteryCost
        let key = PassportStatsMemo.Key(revision: store.revision, scope: scope, currency: currency, rates: rates,
                                        groups: groups, counting: counting, countsLotteryCost: countsLotteryCost,
                                        day: CalendarDay(.now, in: .gregorian(in: Event.publishedZone)),
                                        past: past.map(\.id), attended: attended.map(\.id))
        return statsMemo.stats(for: key) {
            var stats = PassportStats(events: PassportStats.events(attended, in: scope),
                                      lotteriesOf: PassportStats.events(past, in: scope),
                                      currency: currency, rates: rates, groups: groups, counting: counting,
                                      countsLotteryCost: countsLotteryCost) {
                store.tracking(for: $0)
            }
            stats.comparison = PassportComparison(of: stats, in: scope, attended: attended, past: past,
                                                  rates: rates) { store.tracking(for: $0) }
            return stats
        }
    }

    /// What ``stats`` last worked out — see there.
    @State private var statsMemo = PassportStatsMemo()

    private var currency: String { spendingCurrency ?? defaultCurrency }

    /// Whether any ticket the reader went to was paid in a currency other
    /// than the one the card adds up in — the only time the rates are asked
    /// for. Over the whole library rather than the year, so a year chip does
    /// not set off a read. A pass is paid for on its round rather than on the
    /// event (``LotteryEntry/price``), and is converted like any other; so is
    /// what a round cost beside its ticket (``LotteryEntry/extraCost``) — a
    /// lottery's only while it is counted.
    private var needsRates: Bool {
        attended.contains { event in
            let record = store.tracking(for: event)
            let passes = record.draws.lazy.filter { $0.isPass && $0.holdsTicket }.compactMap(\.price)
            return record.price.map { $0.currency != currency } ?? false
                || passes.contains { $0.currency != currency }
                || record.lotteries.lazy.filter { countsLotteryCost || $0.isFirstCome }.compactMap(\.extraCost).contains { $0.currency != currency }
        }
    }

    var body: some View {
        let stats = self.stats
        // Once a drawing, over the whole library: the chips read it three
        // times, in either of the places they can stand.
        let years = self.years
        let review = PassportStats.reviewYear(in: scope, of: years)
        Group {
            if isTriptych {
                // The columns' own margins meet between them, twice a margin.
                //
                // One band under the title and the chips across all three
                // (``barBand``), as across an iPad's two pages, and none of
                // the columns' own edges: the system draws one only for the
                // column the bar follows, and the other two ran under the
                // title and the chips unfrosted.
                HStack(alignment: .top, spacing: -16) {
                    page { places(stats, review: review) }
                        .modifier(PageUnderBar(page: PassportPage.first, pages: $pagesUnderBar, isTracking: true))
                    page {
                        rankings(stats)
                        spending(stats)
                    }
                    .modifier(PageUnderBar(page: PassportPage.second, pages: $pagesUnderBar, isTracking: true))
                    page { lotteries(stats) }
                        .modifier(PageUnderBar(page: PassportPage.third, pages: $pagesUnderBar, isTracking: true))
                }
                .scrollEdgeEffectHidden(true, for: .top)
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { barDepth = $0 }
                .overlay(alignment: .top) { barBand }
            } else if let fold, showsBook {
                // Two pages, as `DuoBookPassport.dc.html` draws the Duo held
                // like a book: where the reader went and who and where most
                // on the one before the fold, under the title, and how the
                // tickets were had on the one after. Each scrolls on its own,
                // and so laid out last and first.
                //
                // The year chips stand under the bar over both pages, the
                // second page under them on the Duo too rather than from the
                // top of the screen as the board draws it. Neither page draws
                // a blur of its own under them: the system draws a scroll
                // view's edge under the bar for that scroll view alone, a
                // frosted band for the one the bar follows and a faint fade,
                // or none, for the other, and the two stopped at the middle.
                // On an iPad and a Mac one band runs across the screen instead
                // (``barBand``) — on a Mac under the title and the chips beside
                // it, where without it the pages ran under them unfrosted; on
                // the Duo, on Shawn's word, none does.
                FoldSplitLayout(fold: fold) {
                    secondPage(stats)
                    firstPage(stats, review: review)
                }
                .scrollEdgeEffectHidden(true, for: .top)
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { barDepth = $0 }
                .overlay(alignment: .top) {
                    if barEdge == nil { barBand }
                }
                .safeAreaBar(edge: .top) {
                    if !isMac { yearChips(years) }
                }
            } else {
                page {
                    places(stats, review: review)
                    tickets(stats)
                    rankings(stats)
                }
                .modifier(PageUnderBar(page: PassportPage.first, pages: $pagesUnderBar, isTracking: true))
                // On the band the wider layouts stand their chips on
                // (``barBand``): the bar's own edge had faded out by the time
                // it reached them, and the cards were read through the chips.
                .scrollEdgeEffectHidden(true, for: .top)
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { barDepth = $0 }
                .overlay(alignment: .top) { barBand }
                .safeAreaBar(edge: .top) {
                    if !isMac { yearChips(years).padding(.vertical, 10) }
                }
            }
        }
        // On a Mac the year chips stand on the title's line, as the Mac design
        // draws them, in every layout.
        .largeTitleOnMac(Text("Event Passport")) { yearChips(years) }
        .readingFold(into: $fold)
        .onGeometryChange(for: Bool.self) {
            isMac && $0.size.width >= Self.leastTriptychWidth
        } action: { isTriptych = $0 }
        .readingDuoOpening(into: $isOpening, fold: fold)
        .onAppear { isShown = true }
        .onDisappear { isShown = false }
        .washBackground()
        .navigationTitle("Event Passport")
        // Inline rather than large on one page: iOS 26 draws a large title in
        // the scrolling content, where the year bar inset lands on top of it.
        // Large over the Duo's two, where the bar holds the title alone and
        // the board heads the first page with it. Never large on a Mac, which
        // draws its own title (``largeTitleOnMac``).
        .navigationBarTitleDisplayMode(showsBook && !isMac ? .large : .inline)
        .task(id: store.revision) { readPlacings() }
        .task(id: needsRates) {
            if needsRates { await ExchangeRates.shared.refreshIfStale() }
        }
        // A year is only ever offered while the reader has something in it, so
        // a removal here or a merge from another device can take the chosen one
        // away underneath the screen — leaving nine cards filtered to a year
        // with no chip lit to say which, or none at all once the bar drops to a
        // single year and hides itself. Either way the filter has outlived the
        // control that sets it, and the screen falls back to what it opens on.
        .onChange(of: years) { _, available in
            if case .year(let year) = scope, available.count <= 1 || !available.contains(year) {
                withAnimation(.snappy) { scope = .allTime }
            }
            // Its picture goes with it, rather than being drawn again over
            // all time under the year's name.
            if case .review(let year) = sharing,
               PassportStats.reviewYear(in: scope, of: available) != year { sharing = nil }
        }
        // Every See All opens a drawer rather than pushing a screen: every one
        // of these lists is the card it sits under, read to the end, and the
        // reader is meant to put it back down where they were. The cards'
        // own are opened here too, so an open one outlives its card.
        //
        // The spans are read off the stats again rather than carried in the
        // enum, so the drawer is always the slice the card was showing.
        .passportDrawer(item: $openExtreme) { extreme in
            PassportExtremesSheet(extreme: extreme, spans: extreme.spans(of: stats))
        }
        .passportDrawer(item: $openRanking) { PassportRankingSheet(ranking: $0) }
        .passportDrawer(item: $openMap) {
            PassportMapSheet(opening: $0, venues: venues(on: stats), total: stats.venues, scope: scope)
        }
        .passportDrawer(item: $openPrefectures) { _ in
            PassportPrefecturesSheet(visited: stats.visitedPrefectures,
                                     venuesElsewhere: stats.venuesInNoPrefecture, scope: scope)
        }
        .passportDrawer(item: $openLotteryList) { PassportLotteryCard.drawer($0, stats: stats) }
        .passportDrawer(item: $openTicketList) {
            PassportSpendingCard.drawer($0, stats: stats, seatFilter: seatFilter)
        }
        .sheet(item: $reviewing) { TicketReviewView(events: $0.events).macSheetSize(.form) }
        .sheet(item: $openGroups) { _ in PerformerGroupsSheet().macSheetSize(.form) }
        // A card as a picture, drawn from the card as it stands; drawn again
        // as anything it is read from moves.
        .sheet(item: $sharing) { card in
            Group {
                if case .review(let year) = card {
                    // Which of the year's songs were new takes every set list
                    // before it too.
                    let attended = self.attended
                    SetListsReader(events: attended.filter { PassportStats.year(of: $0) <= year }) { reading in
                        shareSheet(of: card, stats: stats, firsts: PassportFirsts(
                            in: year, attended: attended,
                            songs: reading.setLists.isSettled ? reading.heard.firsts : nil))
                    }
                } else {
                    shareSheet(of: card, stats: stats)
                }
            }
            .macSheetSize(.form)
        }
        // An event named on this screen opens the same sheet every list in
        // the app ends in.
        .eventSheet($openEvent)
        // Over the Duo's two pages a drawer opens over the second, beside
        // the fold, rather than as a sheet across it — see
        // ``View/passportDrawer(item:content:)``. Outside every drawer above,
        // so each can hand its drawer up through the environment.
        .environment(\.passportDrawers, drawersBeside ? drawers : nil)
        // Nothing held back while an event opened from a drawer holds a sheet
        // up: put away, the drawer's sheet would take it along.
        .environment(\.holdsPassportSheets, heldBeside == nil && (isOpening || !isShown))
        .overlay {
            ZStack {
                // Out of sight, rather than gone, while the screen is one page
                // and an event opened from the panel holds a sheet up.
                if let drawer = drawers.open, drawersBeside {
                    PassportDrawerPanel(drawer: drawer, fold: fold, isTucked: !showsBook)
                }
            }
            .animation(.snappy, value: drawers.open?.id)
        }
        // Outside the drawers, their sheets and the panel, so an event's
        // page opened from any of them says here.
        .environment(\.eventSheetsHold, sheetsHold)
        .onChange(of: sheetsHold.isHeld) { _, isHeld in
            heldBeside = isHeld ? drawersBeside : nil
        }
        // Folded, an open drawer is its presenter's sheet again; whatever is
        // open as the Duo opens is handed back here.
        .onChange(of: drawersBeside) { if !drawersBeside { drawers.open = nil } }
        // The pages laid out afresh start at their tops: one scrolled in under
        // the bar before kept the band up over pages at rest.
        .onChange(of: isTriptych) { pagesUnderBar = [] }
        .onChange(of: showsBook) { pagesUnderBar = [] }
    }

    // MARK: - The pages

    /// The blur under the bar and the year chips, across every page side by
    /// side: from the top of the screen to the foot of the chips, frosted as
    /// the bar's own edge is over the page it follows, and faded out over its
    /// last few points rather than cut off in a line. Only once a page has
    /// been scrolled in under the bar, as the system's own edge shows only
    /// over what passes beneath it: drawn at rest, it greyed the wash at the
    /// top of the screen.
    private var barBand: some View {
        Rectangle()
            .fill(.bar)
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: 0.82),
                                       .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(height: barDepth + Self.bandFade)
            .opacity(pagesUnderBar.isEmpty ? 0 : 1)
            .animation(.easeOut(duration: 0.2), value: pagesUnderBar.isEmpty)
            .frame(maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(.container, edges: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// How far past the chips the band runs, fading out.
    private static let bandFade: CGFloat = 12

    /// The one page, one of an iPad's two, or one of a Mac's three columns,
    /// for ``barBand``.
    private enum PassportPage { case first, second, third }

    /// The page before the fold: where the reader went, and who and where
    /// most.
    private func firstPage(_ stats: PassportStats, review: Int?) -> some View {
        page {
            places(stats, review: review)
            rankings(stats)
        }
        .modifier(PageUnderBar(page: PassportPage.first, pages: $pagesUnderBar, isTracking: barEdge == nil))
        .castingShadowsToTheFold()
    }

    /// The page after the fold: how the tickets were had.
    private func secondPage(_ stats: PassportStats) -> some View {
        page { tickets(stats) }
            .modifier(PageUnderBar(page: PassportPage.second, pages: $pagesUnderBar, isTracking: barEdge == nil))
            .castingShadowsToTheFold()
            .standingAfterTheFold(underTheBar: true)
    }

    /// A scrolling column of cards.
    private func page(@ViewBuilder _ cards: () -> some View) -> some View {
        ScrollView {
            VStack(spacing: 14) { cards() }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
    }

    /// Where the reader has been: the map and its totals, the events, the
    /// time spent at them and the songs heard there — and over them, where the
    /// page is one year's, the way to that year as a picture.
    @ViewBuilder
    private func places(_ stats: PassportStats, review: Int?) -> some View {
        // Over the year chosen: a year of lotteries alone has nothing to
        // stamp, and is said so rather than drawn as a map of none.
        if stats.totalEvents == 0 {
            emptyState
        } else {
            if let review {
                PassportReviewRow(year: review) { sharing = .review(review) }
            }
            Apart { summaryCard(stats) }
            PassportEventsCard(stats: stats, cadence: $cadence) { sharing = .events }
            Apart { timeCard(stats) }
            Apart {
                PassportSongsCard(events: stats.events, comparison: stats.comparison, scope: scope,
                                  limit: Self.cardLimit) { sharing = .songs }
            }
        }
    }

    /// How the tickets were had and what they cost.
    @ViewBuilder
    private func tickets(_ stats: PassportStats) -> some View {
        lotteries(stats)
        spending(stats)
    }

    /// How the lotteries went — under the empty state too: lotteries tried
    /// for and lost are the reader's record before any ticket is.
    @ViewBuilder
    private func lotteries(_ stats: PassportStats) -> some View {
        if !stats.topLotteries.isEmpty {
            PassportLotteryCard(stats: stats, limit: Self.cardLimit,
                                openList: $openLotteryList, share: { sharing = .lotteries }) { openEvent = $0 }
        }
    }

    /// What the tickets cost.
    @ViewBuilder
    private func spending(_ stats: PassportStats) -> some View {
        // With nothing but lotteries paid for and those left out, it still
        // stands, to count them again.
        if !stats.tickets.isEmpty || stats.unconvertedTickets > 0 || stats.hasLotteryCost {
            PassportSpendingCard(
                stats: stats,
                currency: Binding(get: { currency }, set: { spendingCurrency = $0 }),
                defaultCurrency: defaultCurrency,
                seatFilter: $seatFilter,
                openList: $openTicketList,
                share: { sharing = .spending }
            ) { openEvent = $0 }
        }
    }

    /// Who and where most.
    @ViewBuilder
    private func rankings(_ stats: PassportStats) -> some View {
        if !stats.topPerformers.isEmpty { Apart { performersCard(stats) } }
        if !stats.topVenues.isEmpty { Apart { venuesCard(stats) } }
    }

    // MARK: - A card as a picture

    /// The sheet `card` is shared from — a year's with what was new in it,
    /// `firsts`.
    private func shareSheet(of card: PassportCard, stats: PassportStats,
                            firsts: PassportFirsts? = nil) -> some View {
        PassportShareSheet(
            card: card, scope: shareScope(of: card),
            drawing: ShareDrawing(revision: store.revision, placed: placings.count,
                                  playlists: ApplePlaylists.shared.revision,
                                  rates: ExchangeRates.shared.rates?.published, firsts: firsts),
            map: card == .summary || card.isReview
                ? PassportMapPicture.Request(rect: PassportMapFrame.japan(for: venues(on: stats)),
                                             aspect: Self.mapAspect)
                : nil,
            parts: card.isReview ? reviewParts(of: stats, firsts: firsts) : []
        ) { picture, parts in
            sharedCard(card, stats: stats, picture: picture, parts: parts, firsts: firsts)
        }
    }

    /// The parts of a year's picture the year has something for.
    private func reviewParts(of stats: PassportStats, firsts: PassportFirsts?) -> [PassportReviewPart] {
        PassportReviewPart.allCases.filter { part in
            switch part {
            case .months: true
            case .firsts: firsts != nil
            case .songs: KeptSetLists(events: stats.events, store: store).hasSongs
            case .winRate: stats.lotteryTally.drawn > 0
            case .spending: !stats.tickets.isEmpty
            }
        }
    }

    /// `card` as ``PassportShareSheet`` draws it: as it stands on screen,
    /// read over the same slice, cut the same way and in the same currency,
    /// with the map as `picture` and the events with their total — and a
    /// year's with those of its `parts` the reader left in.
    @ViewBuilder
    private func sharedCard(_ card: PassportCard, stats: PassportStats, picture: PassportMapPicture?,
                            parts: Set<PassportReviewPart>, firsts: PassportFirsts?) -> some View {
        switch card {
        case .summary:
            summaryCard(stats, asPicture: true, map: picture)
        case .events:
            PassportEventsCard(stats: stats, cadence: .constant(cadence)) {}
        case .time:
            timeCard(stats)
        case .songs:
            songsPicture(stats)
        case .performers:
            performersCard(stats)
        case .venues:
            venuesCard(stats)
        case .lotteries:
            PassportLotteryCard(stats: stats, limit: Self.cardLimit,
                                openList: .constant(nil), share: {}) { _ in }
        case .spending:
            PassportSpendingCard(
                stats: stats,
                currency: .constant(currency),
                defaultCurrency: defaultCurrency,
                seatFilter: .constant(seatFilter),
                openList: .constant(nil),
                share: {}
            ) { _ in }
        case .review(let year):
            Apart { reviewCards(of: year, stats: stats, picture: picture, parts: parts, firsts: firsts) }
        }
    }

    private func songsPicture(_ stats: PassportStats) -> some View {
        let kept = KeptSetLists(events: stats.events, store: store)
        let before = KeptSetLists(events: stats.comparison?.attended ?? [], store: store)
        let heard = kept.heard
        return PassportSongsPanel(
            heard: heard,
            change: stats.comparison?.songs(kept.whole(heard), before: before.whole(before.heard)),
            scope: scope, limit: Self.cardLimit)
    }

    /// A year as one picture: the Passport's own cards under the year, the
    /// events kept to their months and the lotteries to their rate, with what
    /// was new in it — and of `parts`, only those the reader left in.
    private func reviewCards(of year: Int, stats: PassportStats, picture: PassportMapPicture?,
                             parts: Set<PassportReviewPart>, firsts: PassportFirsts?) -> some View {
        VStack(spacing: 14) {
            PassportReviewHeading(year: year)
            Apart { summaryCard(stats, asPicture: true, map: picture) }
            if parts.contains(.months) {
                PassportEventsCard(stats: stats, isBrief: true, cadence: .constant(.month)) {}
            }
            // Without the songs, nothing says how many of them were new.
            if parts.contains(.firsts), let firsts = parts.contains(.songs) ? firsts : firsts?.withoutSongs {
                PassportFirstsCard(firsts: firsts)
            }
            rankings(stats)
            if parts.contains(.songs) { Apart { songsPicture(stats) } }
            if parts.contains(.winRate) {
                PassportLotteryCard(stats: stats, limit: Self.cardLimit, isBrief: true,
                                    openList: .constant(nil), share: {}) { _ in }
            }
            Apart { PassportReviewEndsCard(stats: stats, isOver: PassportStats.isOver(year)) }
            if parts.contains(.spending) {
                PassportSpendingCard(
                    stats: stats,
                    currency: .constant(stats.currency),
                    defaultCurrency: defaultCurrency,
                    isBrief: true,
                    seatFilter: .constant(nil),
                    openList: .constant(nil),
                    share: {}
                ) { _ in }
            }
        }
    }

    /// The slice a card's picture names itself by: the page's, or the year a
    /// review is of — which a library of one year reads as All Time.
    private func shareScope(of card: PassportCard) -> PassportScope {
        if case .review(let year) = card { .year(year) } else { scope }
    }

    /// What a card drawn as a picture is read from, besides what cannot move
    /// while the sheet is up: the library, the halls placed on the map, the
    /// set lists' playlists and the exchange rates — and what was new in a
    /// year, which the last playlist to be found missing settles.
    private struct ShareDrawing: Hashable {
        let revision: Int
        let placed: Int
        let playlists: Int
        let rates: Date?
        let firsts: PassportFirsts?
    }

    // MARK: - The year the screen is read over

    /// The years the reader has something in, newest first, behind All Time:
    /// an event they went to, or a lottery they tried — the lottery card is
    /// counted over every past event, so a year of lotteries lost is a year
    /// it has something to say about.
    private var years: [Int] {
        PassportStats.years(of: past.filter { store.hasAttended($0) || !store.tracking(for: $0).lotteryRounds.isEmpty })
    }

    /// The year chips, in a row that scrolls sideways once there are more of
    /// them than fit.
    ///
    /// Kept above the scroll rather than in it, because they govern every card
    /// underneath: the reader has to be able to see which year they are reading
    /// without scrolling back for it.
    ///
    /// Hidden entirely for a library that spans one year — a filter offering
    /// All Time and 2026 over the same events is a control with nothing to do.
    @ViewBuilder
    private func yearChips(_ years: [Int]) -> some View {
        if years.count > 1 {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    chip(for: .allTime)
                    ForEach(years, id: \.self) { chip(for: .year($0)) }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            // Given an explicit height rather than left to find one: a
            // horizontal `ScrollView` accepts every point of height it is
            // offered, and inset against the top of the screen it is offered
            // the whole screen — which swallowed the navigation bar whole.
            .frame(height: 36)
        }
    }

    /// The chosen year is filled rather than merely tinted.
    ///
    /// Every other chip in the app tints its label and leaves its pill alone,
    /// because those filters narrow a list the reader can still see the whole
    /// of. This one silently changes nine cards at once, so it is the one
    /// filter worth reading from across the room.
    private func chip(for option: PassportScope) -> some View {
        let isOn = scope == option
        return Button {
            withAnimation(.snappy) { scope = option }
        } label: {
            option.chipLabel
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(isOn ? Color.white : .secondary)
                .lineLimit(1)
                .padding(.horizontal, 15)
                .padding(.vertical, 9)
                .background {
                    if isOn { Capsule().fill(Color.solidTint) }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassCapsule(interactive: true)
    }

    // MARK: - What it adds up to, and where

    /// What the slice comes to: the country across the top, and under it the
    /// counts that country is made of.
    ///
    /// One panel rather than three, and the map first, the way a passport
    /// opens: the picture is the thing, and the figures are what is stamped
    /// under it. The map runs to the panel's own edges rather than sitting
    /// inset inside it, so nothing is drawn around it twice.
    ///
    /// Drawn `asPicture`, the map is `map`, a picture of it taken ahead, at
    /// a phone's proportion — and left out where none could be taken.
    private func summaryCard(_ stats: PassportStats, asPicture: Bool = false,
                             map picture: PassportMapPicture? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !asPicture || picture != nil {
                PassportCountryMap(venues: venues(on: stats), prefectures: stats.prefectures, picture: picture,
                                   open: { openMap = $0 },
                                   openPrefectures: { openPrefectures = PassportPrefecturesOpening() },
                                   share: { sharing = .summary })
                    // Wider over the Duo's first page, in the board's
                    // proportion: square there, the map alone filled the
                    // screen's height. The whole country still fits — with
                    // more sea either side.
                    .modifier(PassportMapShape(aspect: !asPicture && (showsBook || isTriptych)
                                               ? 439 / 290 : Self.mapAspect))
            }

            figures(stats)
                .padding(16)
        }
        // Clipped as well as set on a panel: the panel is only the background,
        // and the map would otherwise square off its top corners.
        .clipShape(.rect(cornerRadius: 28, style: .continuous))
        .panel(cornerRadius: 28)
    }

    /// The map's proportion on one page.
    private static let mapAspect: CGFloat = 1 / 0.98

    /// What the slice adds up to, set out the way a passport sets out its
    /// holder: the two that say how much across the top, the three that say
    /// how many under them.
    ///
    /// Bare rather than five tiles — a panel holding tiles is a box of boxes —
    /// and named over the figure rather than under it, which is the other way
    /// round from the row of four in the card below. Those four are one number
    /// said four ways, so the figure leads;
    /// these five are five different facts, so the name does.
    ///
    /// A year's first two say how they stand against the year before. Hung
    /// from the top, so the figures stay level where only one of them can.
    private func figures(_ stats: PassportStats) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                figure("Events", size: 30, change: stats.comparison?.events) {
                    Text(stats.totalEvents.formatted())
                }
                figure("Total Time", size: 30, change: stats.comparison?.time) {
                    DurationLabel(seconds: stats.totalDuration, size: 30)
                }
            }
            HStack(alignment: .bottom, spacing: 14) {
                figure("Venues", size: 22) {
                    Text(stats.venues.formatted())
                }
                figure("Performers", size: 22) {
                    Text(stats.performers.formatted())
                }
                figure("Lottery Entries", size: 22) {
                    Text(stats.lotteryEntries.formatted())
                }
            }
        }
    }

    /// One figure and what it counts.
    ///
    /// The name is drawn exactly as the four names under the total in the card
    /// below are, because it is the same kind of thing: two rows of small
    /// labelled figures a panel apart should not be set two different ways.
    private func figure(
        _ label: LocalizedStringKey, size: CGFloat, change: PassportChange? = nil,
        @ViewBuilder value: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            value()
                .font(.system(size: size, weight: .bold))
                .kerning(-0.7)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let change { PassportChangeLabel(change: change) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Time at events

    /// The total, the three ways of reading it the design asks for, and the two
    /// ends of the library under them.
    ///
    /// Every number here is over ``PassportStats/timedEvents`` rather than over
    /// the whole slice, because Eventernote announces most dates long before it
    /// publishes a finish time.
    ///
    /// The shortest and longest events sit in this panel rather than their own:
    /// they are the same measurement read at its extremes — a forty-minute
    /// in-store and a six-hour summer festival — and they are only worth
    /// printing once there are two timed events for them to be the ends of.
    private func timeCard(_ stats: PassportStats) -> some View {
        let minutes = Int(stats.totalDuration / 60)
        return VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Time at Events") {
                PassportShareButton { sharing = .time }
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    unit(minutes / 60, suffix: "h")
                    unit(minutes % 60, suffix: "m").padding(.leading, 8)
                }
                if let change = stats.comparison?.time { PassportChangeLabel(change: change) }
            }
            .accessibilityElement(children: .combine)

            let hours = stats.totalDuration / 3600
            HStack(spacing: 0) {
                breakdown(hours / 24, format: .number.precision(.fractionLength(1)),
                          label: "Days", isFirst: true)
                breakdown(hours / 720, format: .number.precision(.fractionLength(2)),
                          label: "Months", isFirst: false)
                breakdown(hours / 8760, format: .number.precision(.fractionLength(3)),
                          label: "Years", isFirst: false)
                average(stats)
            }

            if stats.timedEvents >= 2 {
                extremes(.shortest, PassportExtreme.shortest.spans(of: stats))
                extremes(.longest, PassportExtreme.longest.spans(of: stats))
            }
        }
        .padding(16)
        .panel(cornerRadius: 28)
    }

    private func unit(_ value: Int, suffix: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(value.formatted())
                .font(.system(size: 40, weight: .bold))
                .kerning(-1.4)
                .monospacedDigit()
            Text(verbatim: suffix)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.secondary)
        }
    }

    private func breakdown(
        _ value: Double, format: FloatingPointFormatStyle<Double>,
        label: LocalizedStringKey, isFirst: Bool
    ) -> some View {
        cell(Text(value.formatted(format)), label: label, isFirst: isFirst)
    }

    /// How long an average event runs — over the events that can say, so the
    /// average is of the same events the total is.
    private func average(_ stats: PassportStats) -> some View {
        let seconds = stats.timedEvents > 0 ? stats.totalDuration / Double(stats.timedEvents) : 0
        return cell(DurationLabel(seconds: seconds), label: "Avg. Time", isFirst: false)
    }

    /// An equal share of the row: the time card's four readings are one
    /// figure said four ways at much the same width, and columns line them up.
    private func cell(_ value: some View, label: LocalizedStringKey, isFirst: Bool) -> some View {
        passportReading(value, label: label)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, isFirst ? 0 : 14)
    }

    // MARK: - The briefest event and the longest

    /// One end of the library, ruled off from whatever sits above it — the
    /// breakdown for the shortest, the shortest for the longest.
    ///
    /// The event itself, and a See All to the rest under it. One row
    /// rather than five, because these two sit inside the time card now: the
    /// card is about the total, and ten rows of extremes under it would be the
    /// larger half of a panel that is not about them.
    @ViewBuilder
    private func extremes(
        _ extreme: PassportExtreme, _ spans: [PassportStats.Span]
    ) -> some View {
        if let first = spans.first {
            VStack(alignment: .leading, spacing: 11) {
                Text(extreme.title)
                    .font(.system(size: 15.5, weight: .bold))
                // The row itself is the target, the way a ranked row is: the
                // whole line is the event.
                Button { openEvent = first.event } label: { PassportSpanRow(span: first).opensPassportRow() }
                    .buttonStyle(.plain)
                if spans.count > 1 {
                    PassportSeeAll { openExtreme = extreme }
                }
            }
            .padding(.top, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Divider() }
        }
    }

    // MARK: - Who, and where

    private func performersCard(_ stats: PassportStats) -> some View {
        rankCard(.performers, title: "Top Performers", rows: stats.topPerformers, total: stats.totalEvents,
                 tint: .trackAttended, showsShare: true,
                 seeAll: stats.topPerformers.count > Self.cardLimit ? .performers(scope) : nil) {
            AttendedLink(subject: .performer($0.name), scope: scope, counting: counting)
        } control: {
            PerformerCountingMenu(counting: $counting, hasGroups: !store.performerGroups.isEmpty) {
                openGroups = PerformerGroupsOpening()
            }
        }
    }

    private func venuesCard(_ stats: PassportStats) -> some View {
        rankCard(.venues, title: "Top Venues", rows: stats.topVenues, total: stats.totalEvents,
                 tint: .brandTint, showsShare: false,
                 seeAll: stats.topVenues.count > Self.cardLimit
                     ? .venues(scope) : nil) { AttendedLink(subject: .venue($0.name), scope: scope) }
    }

    /// The two ranked cards are one card: the same rows, the same bar, the same
    /// way into the whole list. Only the tint and what a row pushes differ, and
    /// writing them twice is how the two drift apart.
    ///
    /// A row opens what the reader went to there, in this slice
    /// (``AttendedHistoryView``), the performer's or the hall's own page a row
    /// further on.
    private func rankCard<Value: Hashable, Control: View>(
        _ card: PassportCard, title: LocalizedStringKey, rows: [PassportStats.Ranking], total: Int,
        tint: Color, showsShare: Bool, seeAll: PassportRanking?,
        destination: @escaping (PassportStats.Ranking) -> Value,
        @ViewBuilder control: () -> Control = { EmptyView() }
    ) -> some View {
        let shown = Array(rows.prefix(Self.cardLimit))
        let most = max(1, shown.first?.count ?? 1)
        return VStack(alignment: .leading, spacing: 13) {
            // The title gives way, not the capsules: a little smaller beside
            // two of them rather than broken over two lines.
            CardHeader(title: title) {
                control().fixedSize()
                PassportShareButton { sharing = card }.fixedSize()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            ForEach(shown) { row in
                PassportRowLink(value: destination(row)) {
                    PassportRankRow(row: row, most: most, total: total,
                                    tint: tint, showsShare: showsShare)
                }
            }
            if let seeAll {
                PassportSeeAll { openRanking = seeAll }
            }
        }
        .padding(16)
        .panel(cornerRadius: 28)
    }

    // MARK: - The empty screen

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "person.text.rectangle")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.tertiary)
            Text("Nothing to stamp yet")
                .font(.system(size: 17, weight: .bold))
            Text("Record your ticket for each event you go to — a lottery won or a seat got — on its page. Once its date has passed it is counted here.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            // Every past event in the year shown with nothing written down,
            // not only what has come since the last pass: an empty Passport
            // is the reader asking where it went.
            let unticketed = PassportStats.events(past, in: scope).filter(store.awaitsTicket)
            if !unticketed.isEmpty {
                Button("Record Tickets") {
                    reviewing = TicketReviewList(events: unticketed)
                }
                .buttonStyle(.borderedProminent)
                .tint(.solidTint)
                .padding(.top, 6)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .panel(cornerRadius: 28)
        .padding(.top, 30)
    }

    // MARK: - Placing the halls

    /// The slice's halls that have been placed, busiest first.
    ///
    /// Abroad where its address names no prefecture and its own clock is not
    /// Japan's — or, where nothing has said which clock it keeps, where it
    /// stands outside the country as the map frames it.
    private func venues(on stats: PassportStats) -> [VisitedVenue] {
        var held: [String: VenuePlaces.Placing] = [:]
        for event in stats.events where held[event.venue] == nil {
            held[event.venue] = placings[event.id]
        }
        let country = PassportMapFrame.japan(reachingOkinawa: true)
        return stats.topVenues.compactMap { ranking in
            guard let placing = held[ranking.name] else { return nil }
            let coordinate = placing.item.location.coordinate
            let isAbroad = ranking.detail == nil
                && (placing.timeZone.map { $0.identifier != Event.publishedZone.identifier }
                    ?? !country.contains(MKMapPoint(coordinate)))
            return VisitedVenue(name: ranking.name, prefecture: ranking.detail, count: ranking.count,
                                isAbroad: isAbroad, coordinate: coordinate)
        }
    }

    /// What has already been looked up, and nothing more.
    ///
    /// Asks the network nothing: this is the answers an event's sheet, a hall's
    /// page and the placement run behind an import have written down between
    /// them. A hall none of those has reached is simply absent until one of
    /// them does — or until Settings' Refresh Venue Locations, the one place
    /// that asks about every hall. The Passport itself refreshes nothing: it
    /// is the reader's record read back, not a view of the site.
    private func readPlacings() {
        placings = VenuePlaces.shared.mapItems(for: attended)
    }

}

/// One of the readings under a card's total, at its own width. Ruled off from
/// nothing: four figures under one number are four ways of saying it, and a
/// rule between them reads as a boundary that isn't there.
///
/// How the readings share a row is the card's to say — see
/// ``EventPassportView`` `cell` and ``PassportSpendingCard``.
func passportReading(_ value: some View, label: LocalizedStringKey, spacing: CGFloat = 5) -> some View {
    VStack(alignment: .leading, spacing: spacing) {
        value
            .font(.system(size: 16, weight: .bold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        // No shrink-to-fit: all four labels are a word or two, and a
        // label drawn a point smaller than the three beside it reads as a
        // mistake rather than as a fit.
        Text(label)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
    .accessibilityElement(children: .combine)
}

/// How a total stands against the year before, under it: "+5 vs 2025". Small
/// and grey whichever way it went — the total is the reading, and more spent
/// or fewer events is neither good news nor bad.
struct PassportChangeLabel: View {
    let change: PassportChange

    var body: some View {
        let amount = self.amount.fontWeight(.semibold)
        let year = String(change.year)
        (change.isToDate ? Text("\(amount) vs same period \(year)") : Text("\(amount) vs \(year)"))
            .font(.system(size: 11.5))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private var amount: Text {
        switch change.amount {
        case .count, .percent: Text(verbatim: change.figure)
        case .points(1), .points(-1): Text("\(change.figure) pt")
        case .points: Text("\(change.figure) pts")
        }
    }
}

/// The Passport's figures as last worked out, and what they were worked out
/// from: the library's ``EventStore/revision`` — every write to a record or
/// to an event's facts moves it — the year, the currency and its rates, the
/// day, and which events were past and attended, since an event's day ending
/// moves it across with nothing written.
///
/// A class held in `@State`, so keeping a new answer is not a change of
/// state and draws nothing again.
private final class PassportStatsMemo {
    struct Key: Equatable {
        let revision: Int
        let scope: PassportScope
        let currency: String
        let rates: CurrencyRates?
        let groups: PerformerGroups
        let counting: PerformerCounting
        let countsLotteryCost: Bool
        /// Today in Japan, up to which the year before is counted
        /// (``PassportComparison``).
        let day: CalendarDay
        let past: [Event.ID]
        let attended: [Event.ID]
    }

    private var kept: (key: Key, stats: PassportStats)?

    func stats(for key: Key, _ make: () -> PassportStats) -> PassportStats {
        if let kept, kept.key == key { return kept.stats }
        let stats = make()
        kept = (key, stats)
        return stats
    }
}

/// A length of time, drawn the way the headline over it is: the figures in the
/// text colour and the units dimmed behind them.
///
/// Its own type because the card now says four durations — the total, the
/// average, and the two ends of the library — and the reader should not have
/// to work out that "2h 36m" and "23h 20m" are the same kind of thing.
///
/// "6h 40m", and "45m" for an event under the hour: the leading "0h" is dropped
/// rather than printed.
private struct DurationLabel: View {
    let seconds: TimeInterval
    var size: CGFloat = 16

    private var minutes: Int { Int(seconds / 60) }

    var body: some View {
        // A space in whatever size this is drawn at rather than a fixed
        // number of points: "24h 50m" at 30pt and the same figure at 15pt in
        // a row of events have to read as the same gap.
        HStack(spacing: size * 0.3) {
            if minutes >= 60 { part(minutes / 60, unit: "h") }
            part(minutes % 60, unit: "m")
        }
        .font(.system(size: size, weight: .bold))
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    /// The unit sits tight against its figure — "24h", not "24 h" — so the
    /// gap in the line is the one between the hours and the minutes.
    private func part(_ value: Int, unit: String) -> some View {
        HStack(spacing: 0) {
            Text(value.formatted())
            Text(verbatim: unit).foregroundStyle(.secondary)
        }
    }
}

/// The map at its proportion of the page's width, and no taller than
/// ``greatestHeight``: on one page the width of an iPad held upright, a
/// proportion near square left the figures under the map at the foot of the
/// screen. The whole country fits either way.
private struct PassportMapShape: ViewModifier {
    let aspect: CGFloat
    /// More than any iPhone's width comes to.
    nonisolated static let greatestHeight: CGFloat = 440

    func body(content: Content) -> some View {
        Shape(aspect: aspect) { content }
    }

    private struct Shape: Layout {
        let aspect: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let width = proposal.replacingUnspecifiedDimensions().width
            return CGSize(width: width, height: min(width / aspect, PassportMapShape.greatestHeight))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for subview in subviews { subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
        }
    }
}

/// How many events the slice holds, and how they fell — across the years,
/// across the year, or across the week.
///
/// Its own card rather than another figure in the panel above, because it is
/// the one reading on this screen that is a shape rather than a number: three
/// events every December and none in between is a fact about the reader that
/// no total can print.
///
/// The cut is the reader's to choose and is deliberately not remembered
/// between visits, for the reason ``PassportScope`` is not: a chart opened on
/// a cut chosen a fortnight ago is a chart that answers a question nobody
/// asked. Held by the Passport, so the card drawn as a picture is cut as it
/// is on screen.
///
/// The total is on the card only as a picture sent by itself: on screen the
/// figures under the map, right over it, have just said it.
private struct PassportEventsCard: View {
    @Environment(\.drawsPassportImage) private var isImage
    let stats: PassportStats
    /// Whether the card is the chart alone, as a year's picture draws it under
    /// the map, which has the total already.
    var isBrief = false
    @Binding var cadence: PassportCadence
    /// Opens the card as a picture (``PassportShareSheet``).
    let share: () -> Void

    /// Which cuts are on offer. A slice inside one year has nothing to say by
    /// year, so the chip is not offered rather than drawn over a single point.
    private var cadences: [PassportCadence] {
        stats.tally(by: .year).count > 1 ? PassportCadence.allCases : [.month, .weekday]
    }

    var body: some View {
        let cadences = self.cadences
        // The cut actually drawn, which is the chosen one unless the year
        // filter has just taken it away underneath the reader.
        let shown = cadences.contains(cadence) ? cadence : .month
        // Once a drawing and handed down: each tally is a pass over every
        // event, and asked for by the bar it was some forty of them.
        let tallies = stats.tally(by: shown)
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: isBrief ? "Events per Month" : "Events") {
                PassportShareButton(action: share)
            }

            if isImage, !isBrief {
                VStack(alignment: .leading, spacing: 2) {
                    Text(stats.totalEvents.formatted())
                        .font(.system(size: 40, weight: .bold))
                        .kerning(-1.4)
                        .monospacedDigit()
                    if let change = stats.comparison?.events { PassportChangeLabel(change: change) }
                }
                .accessibilityElement(children: .combine)
            }
            if !isBrief { picker(of: cadences, shown: shown) }
            chart(of: tallies, by: shown)
                .frame(height: isBrief ? 112 : 148)
                .accessibilityLabel(Text("Events per \(Text(shown.label))"))
        }
        .padding(16)
        .panel(cornerRadius: 28)
    }

    /// Tinted rather than filled, and bare rather than a pill: the year filter
    /// over the whole screen is the one control worth reading from across the
    /// room, and a second capsule inside a panel would both outshout it and
    /// box the card.
    private func picker(of cadences: [PassportCadence], shown: PassportCadence) -> some View {
        HStack(spacing: 6) {
            Text("Events Per")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.trailing, 2)
            ForEach(cadences) { option in
                Button {
                    withAnimation(.snappy) { cadence = option }
                } label: {
                    Text(option.label)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(shown == option ? Color.brandTint : .secondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background {
                            if shown == option {
                                Capsule().fill(Color.brandTint.opacity(0.15))
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Bars for all three cuts, years included.
    ///
    /// A line read better over the years — one follows the other, which is
    /// what a line is for — but it has to be drawn on a scale of its own,
    /// and a point on that scale never quite lands on the name printed under
    /// it. Bars stand *in* their year, so a column and its label cannot come
    /// apart.
    private func chart(of tallies: [PassportStats.Tally], by shown: PassportCadence) -> some View {
        // A share of the space each column is given, except where there are so
        // few columns that the share is a slab: a library two years old should
        // read as two bars rather than as two walls.
        let barWidth: MarkDimension = tallies.count > 4 ? .ratio(0.55) : .fixed(44)
        return Chart(tallies) { tally in
            BarMark(
                x: .value("When", tally.label),
                y: .value("Events", tally.count),
                width: barWidth
            )
            .clipShape(.rect(cornerRadius: 4, style: .continuous))
        }
        .foregroundStyle(Color.brandTint)
        .chartXScale(domain: tallies.map(\.label))
        .modifier(PassportChartStyle())
        .chartXAxis {
            AxisMarks(values: axisLabels(of: tallies, by: shown)) { when in
                axisName(when.as(String.self), centered: true)
            }
        }
    }

    /// Every month and every weekday is named. Years are thinned to five or
    /// six, counted back from the last one so the year the reader is in is
    /// always one of the ones printed — a decade of them named in full is a
    /// smear.
    private func axisLabels(of tallies: [PassportStats.Tally], by shown: PassportCadence) -> [String] {
        guard shown == .year else { return tallies.map(\.label) }
        let step = max(1, (tallies.count + 4) / 5)
        return tallies.enumerated()
            .filter { (tallies.count - 1 - $0.offset) % step == 0 }
            .map(\.element.label)
    }
}

/// What both charts share: a quiet grid, small labels, and no frame around
/// the plot — it is already inside one.
private struct PassportChartStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(.quaternary)
                    // Read as a Double as well as an Int: the counts are
                    // whole events, but a tick between two of them is the
                    // axis's own to place and comes back as one.
                    AxisValueLabel {
                        if let count = value.as(Int.self) ?? value.as(Double.self).map(Int.init) {
                            Text(count.formatted())
                                .font(.system(size: 9.5, weight: .medium))
                                .monospacedDigit()
                                // The colour: an axis dims its labels itself.
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
            }
    }
}

/// One name under the axis, in the small dimmed type both charts label
/// themselves with. Nothing is drawn for a tick whose value is not the kind
/// the chart is scaled by.
///
/// Centred rather than left to find its own place: a label given its own view
/// is hung from its leading edge by default, and the tick under a band — a
/// year, a month, a weekday — is the line between two of them rather than
/// the middle of one, so the name walked half a word off its own column.
private func axisName(_ label: String?, centered: Bool = false) -> some AxisMark {
    AxisValueLabel(centered: centered, anchor: .top) {
        if let label {
            Text(verbatim: label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(Color.secondary)
        }
    }
}

/// One event and how long it ran.
///
/// Its own type rather than a method on the screen for the reason
/// ``PassportRankRow`` is: the card shows one of these and the sheet behind
/// its See All shows the rest, and they are the two things most likely to drift.
private struct PassportSpanRow: View {
    /// Which clock the day and times are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue
    let span: PassportStats.Span

    var body: some View {
        HStack(spacing: 11) {
            VStack(alignment: .leading, spacing: 4) {
                // Two lines here, in ``PassportLotteryRow`` and in
                // ``PassportTicketRow``, as My Events gives it: a tour's
                // nights differ only in how their titles end.
                Text(verbatim: span.event.title)
                    .font(.system(size: 14, weight: .semibold))
                    .titleLines()
                    .multilineTextAlignment(.leading)
                // Day then hall, the way ``PassportLotteryRow`` reads it: two
                // cards of rows a screen apart should not put the same two
                // facts in a different order.
                Text(verbatim: "\(span.event.shown(on: timeDisplay).dayLine) · \(span.event.venue)")
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            DurationLabel(seconds: span.duration, size: 15)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Every timed event, briefest first or longest first, from the end whose
/// See All opened it.
///
/// A drawer rather than a pushed screen: the reader is meant to read it and
/// put it back down where they were, not navigate away from the card that
/// raised the question.
private struct PassportExtremesSheet: View {
    let extreme: PassportExtreme
    let spans: [PassportStats.Span]

    var body: some View {
        // How many were timed, not how many were attended: an event with no
        // finish published is in neither list, and the count says so.
        PassportEventDrawer(eyebrow: Text("^[\(spans.count) timed event](inflect: true)"),
                            title: Text(extreme.title)) { open in
            PassportRuledRows(items: spans) { open($0.event) } row: { PassportSpanRow(span: $0) }
        }
    }
}

/// A Passport drawer of events — the extremes', the tickets', the
/// lotteries' — under its header, each row opening the event it names: a
/// drawer over a drawer rather than a push, because an event's own sheet is
/// what every list in the app opens, and the reader closes it back onto the
/// list they tapped it from.
private struct PassportEventDrawer<Content: View>: View {
    let eyebrow: Text
    let title: Text
    /// The list, handed the way to open one of its events.
    @ViewBuilder let content: (_ open: @escaping (Event) -> Void) -> Content

    @State private var openEvent: Event?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PassportSheetHeader(eyebrow: eyebrow, title: title)
            ScrollView {
                content { openEvent = $0 }
            }
        }
        .washBackground()
        .presentationDetents([.medium, .large])
        .eventSheet($openEvent)
        .opensFromOutside()
    }
}

/// Rows ruled off one under another, each a button — the extremes' drawer's
/// and the tickets': events with a figure each, not a ranking with a bar.
private struct PassportRuledRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let open: (Item) -> Void
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider() }
                Button { open(item) } label: {
                    row(item)
                        .opensPassportRow()
                        .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }
}

/// The whole of one ranked list, behind a card's See All.
///
/// A drawer like the extremes, and a stack inside it, because a row here still
/// opens what the reader went to there, and the performer's or the hall's page
/// from that: the sheet carries its own navigation so the push lands inside
/// the drawer rather than on a screen the reader can no longer see behind it.
private struct PassportRankingSheet: View {
    @Environment(EventStore.self) private var store
    /// Set beside the Duo's fold, where the drawer is drawn on the
    /// Passport's own stack — see ``body``.
    @Environment(\.closesPassportDrawer) private var closesBesideFold

    /// How a group and its members are counted, as on the card.
    @AppStorage(PerformerCounting.storageKey) private var counting = PerformerCounting.groups

    let ranking: PassportRanking

    /// Read here rather than handed in, for the reason the screen reads it:
    /// one slice, derived from the library, so nothing can be stale.
    private var stats: PassportStats {
        PassportStats(events: PassportStats.events(store.library.filter(store.hasAttended),
                                                  in: ranking.scope),
                      groups: store.performerGroups, counting: counting) {
            store.tracking(for: $0)
        }
    }

    var body: some View {
        Group {
            if closesBesideFold != nil {
                // Beside the fold the drawer stands on the Passport's own
                // stack, whose root registers a performer's and a hall's page:
                // a stack inside a stack is not supported, so a row pushes
                // onto the Passport's, the drawer going with the Passport and
                // coming back with it.
                list
                    .washBackground()
            } else {
                NavigationStack {
                    list
                        // Hidden on the root only, so the drawer opens on its
                        // own header and a pushed performer or hall still
                        // gets a bar with a way back.
                        .toolbar(.hidden, for: .navigationBar)
                        .washBackground()
                        .venueDestination()
                        .padNavigationBarOnMac()
                }
            }
        }
        // Opens half-height like the extremes and pulls up to full: these two
        // lists run to as many names as the reader has been to.
        .presentationDetents([.medium, .large])
        .opensFromOutside()
    }

    private var list: some View {
        let stats = self.stats
        let rows = ranking.rows(of: stats)
        let most = max(1, rows.first?.count ?? 1)

        return VStack(alignment: .leading, spacing: 0) {
            PassportSheetHeader(eyebrow: eyebrow(rows.count), title: ranking.title)
            ScrollView {
                VStack(spacing: 13) {
                    ForEach(rows) { row in
                        let label = PassportRankRow(
                            row: row, most: most, total: stats.totalEvents,
                            tint: tint, showsShare: ranking.isPerformers)
                        // What the reader went to there, as a card's row
                        // opens it.
                        NavigationLink(value: AttendedLink(
                            subject: ranking.isPerformers ? .performer(row.name) : .venue(row.name),
                            scope: ranking.scope,
                            counting: ranking.isPerformers ? counting : nil)) { label.opensPassportRow() }
                            .buttonStyle(.plain)
                    }
                }
                .padding(16)
                .panel(cornerRadius: 28)
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    private func eyebrow(_ count: Int) -> Text {
        ranking.isPerformers
            ? Text("^[\(count) performer](inflect: true)")
            : Text("^[\(count) venue](inflect: true)")
    }

    private var tint: Color { ranking.isPerformers ? .trackAttended : .brandTint }
}

/// Keeps whether one of the Passport's pages has been scrolled in under the
/// bar — see `EventPassportView.barBand`. At rest a scroll view holds its
/// content's top at its top inset.
private struct PageUnderBar<Page: Hashable>: ViewModifier {
    let page: Page
    @Binding var pages: Set<Page>
    /// Whether there is a band to show: everywhere but over the Duo's two
    /// pages.
    let isTracking: Bool

    func body(content: Content) -> some View {
        if isTracking {
            content.onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > 0.5
            } action: { _, isUnder in
                if isUnder { pages.insert(page) } else { pages.remove(page) }
            }
        } else {
            content
        }
    }
}

// MARK: - Drawers beside the fold

extension EnvironmentValues {
    /// Where a Passport drawer is handed to be drawn beside an open iPhone
    /// Duo's fold rather than presented as a sheet — set by the Passport over
    /// its two pages, and nil everywhere else.
    @Entry var passportDrawers: PassportDrawers?
    /// How a drawer drawn beside the fold is put away — set on the drawer
    /// there, and nil in a sheet, which is dismissed.
    @Entry var closesPassportDrawer: EnvironmentAction?
    /// Whether the drawer drawn beside the fold is out of sight — see
    /// ``PassportDrawerPanel``.
    @Entry var passportDrawerIsTucked = false
    /// Whether a drawer's sheet is held back: while the Duo opens, until the
    /// fold says whether the drawer is a panel there, and while the Passport
    /// is out of sight — set by the Passport.
    @Entry var holdsPassportSheets = false
}

extension View {
    /// Opens a Passport drawer — a See All, read and put back down — as a
    /// sheet, or over the Duo's two pages, as a panel over the second beside
    /// the fold, as `DuoPassportSheet.dc.html` draws it. A system sheet there
    /// is a form sheet centred across the crease.
    ///
    /// One binding drives both, as an event beside a list does: an open drawer
    /// becomes a sheet as the Duo folds, and a sheet becomes the panel as it
    /// opens. The panel is drawn by the Passport, which each presenter hands
    /// its drawer to through ``PassportDrawers``.
    ///
    /// Presented from the Passport itself, never from a card: the cards are
    /// made again as the Duo opens and folds and its one page becomes two,
    /// and a drawer whose state a card held closed with it.
    func passportDrawer<Item: Identifiable, Drawer: View>(
        item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Drawer
    ) -> some View {
        modifier(PassportDrawerPresenter(item: item, drawer: content))
    }
}

/// The drawer open beside the fold, if one is: held by the Passport over its
/// two pages and handed down to every presenter under it.
@Observable
final class PassportDrawers {
    var open: PassportDrawer?
}

/// One drawer, as handed to the Passport to draw.
///
/// Its content as it stood when it opened — the cards behind are dimmed while
/// it is up, so nothing it was drawn from changes under it but a sync.
struct PassportDrawer {
    let id: AnyHashable
    /// Which presenter opened it, so only that one puts it away.
    let owner: UUID
    let content: AnyView
    let close: EnvironmentAction
}

private struct PassportDrawerPresenter<Item: Identifiable, Drawer: View>: ViewModifier {
    @Environment(\.passportDrawers) private var drawers
    @Environment(\.holdsPassportSheets) private var holdsSheet
    @Binding var item: Item?
    let drawer: (Item) -> Drawer

    @State private var owner = UUID()
    /// The drawer the sheet shows: `item`, while there is no fold to hand it
    /// to. Kept apart from `item` for the reason an event beside a list keeps
    /// its sheet's apart (``View/eventPane(_:)``): SwiftUI says a sheet has
    /// gone by emptying the binding it was presented with, a moment after,
    /// and a sheet put away as the Duo opened would have emptied the panel
    /// that took its drawer over.
    @State private var sheetItem: Item?
    /// Whether a sheet this put away has yet to say so — see ``sheetBinding``.
    @State private var awaitsReceipt = false

    /// What decides whether there is a drawer to hand over.
    private struct Handing: Equatable {
        var besideFold: Bool
        var holdsSheet: Bool
        var item: Item.ID?
    }

    func body(content: Content) -> some View {
        content
            .sheet(item: sheetBinding) { drawer($0).macSheetSize(.form) }
            .onChange(of: Handing(besideFold: drawers != nil, holdsSheet: holdsSheet, item: item?.id),
                      initial: true) { old, new in
                // Across the fold at once, as the fold is read: the system
                // animates the screen changing.
                if old.besideFold == new.besideFold, old.holdsSheet == new.holdsSheet {
                    hand()
                } else {
                    withTransaction(\.disablesAnimations, true) { hand() }
                }
            }
            .onDisappear {
                if drawers?.open?.owner == owner { drawers?.open = nil }
            }
            // A receipt that never comes is not waited for long.
            .task(id: awaitsReceipt) {
                guard awaitsReceipt else { return }
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                awaitsReceipt = false
                withTransaction(\.disablesAnimations, true) { hand() }
            }
    }

    /// The sheet's item, which SwiftUI empties as a sheet goes: only where a
    /// sheet is up does that put the drawer away. Where this put it away
    /// itself, the nil is SwiftUI saying so, up to a second later — and a
    /// sheet brought back meanwhile would take it for the reader putting that
    /// one away. So a sheet put away here is brought back only once its nil
    /// has come, as an event's sheet beside a list is (``View/eventPane(_:)``).
    private var sheetBinding: Binding<Item?> {
        Binding {
            sheetItem
        } set: { new in
            guard new == nil else { return }
            if awaitsReceipt {
                awaitsReceipt = false
                withTransaction(\.disablesAnimations, true) { hand() }
                return
            }
            guard sheetItem != nil else { return }
            sheetItem = nil
            item = nil
        }
    }

    private func hand() {
        guard let drawers else {
            showSheet(holdsSheet ? nil : item)
            return
        }
        showSheet(nil)
        if let item {
            let binding = $item
            drawers.open = PassportDrawer(id: AnyHashable(item.id), owner: owner,
                                          content: AnyView(drawer(item)),
                                          close: EnvironmentAction(id: UUID()) { binding.wrappedValue = nil })
        } else if drawers.open?.owner == owner {
            drawers.open = nil
        }
    }

    /// Puts `item` up as the sheet, or the sheet away — and nothing up again
    /// until the one put away has said so (``sheetBinding``).
    private func showSheet(_ item: Item?) {
        if item == nil {
            if sheetItem != nil { awaitsReceipt = true }
            sheetItem = nil
        } else if !awaitsReceipt {
            sheetItem = item
        }
    }
}

/// A drawer over the second of the Duo's two pages: the panel from the fold
/// to the rail, its top a little under the top of the screen, and the rest of
/// the Passport dimmed behind it — `DuoPassportSheet.dc.html`. Put away with
/// its X, by a tap on what it dims, or by pulling its top down.
///
/// On an iPad, from the middle of the screen to its edge, and from under the
/// bar rather than the top of the screen: the bar there keeps the title, the
/// tab bar and the way back over both pages, and the panel's head ran under
/// them.
private struct PassportDrawerPanel: View {
    @Environment(\.verticalBarEdge) private var barEdge
    let drawer: PassportDrawer
    /// The fold it opens beside — nil while it is tucked away.
    let fold: Fold?
    /// Whether it is out of sight: the screen gone back to one page while an
    /// event opened from it holds a sheet up, which would go with it.
    let isTucked: Bool

    /// How far the panel has been pulled down by its top.
    @State private var pull: CGFloat = 0

    private static let dim = Color(red: 20 / 255, green: 16 / 255, blue: 40 / 255)
    /// How far a pull has to go to put the panel away.
    private static let pullToClose: CGFloat = 80

    var body: some View {
        ZStack(alignment: .topLeading) {
            Self.dim.opacity(0.18)
                .ignoresSafeArea()
                .contentShape(.rect)
                .onTapGesture { drawer.close() }
                .accessibilityHidden(true)
                .transition(.opacity)

            let shape = UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30,
                                               style: .continuous)
            drawer.content
                .environment(\.closesPassportDrawer, drawer.close)
                .environment(\.passportDrawerIsTucked, isTucked)
                .overlay(alignment: .top) { grabber }
                .clipShape(shape)
                .background {
                    shape.fill(.background)
                        .shadow(color: Self.dim.opacity(0.2), radius: 20, y: -10)
                }
                .offset(y: pull)
                .padding(.leading, fold?.frame.maxX ?? 0)
                .padding(.trailing, 8)
                // From the top of the screen, as the board draws it — or from
                // under the bar, without the rail — and down past the home
                // indicator, as a sheet runs.
                .padding(.top, barEdge != nil ? 40 : 8)
                .ignoresSafeArea(.container, edges: barEdge != nil ? [.top, .bottom] : .bottom)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { drawer.close() }
                .transition(.move(edge: .bottom))
        }
        // There still, so whatever was opened from it stays up.
        .opacity(isTucked ? 0 : 1)
        .allowsHitTesting(!isTucked)
        .accessibilityHidden(isTucked)
    }

    /// The handle a sheet carries, and the strip under it a pull starts on.
    private var grabber: some View {
        Capsule()
            .fill(.tertiary)
            .frame(width: 36, height: 5)
            .padding(.top, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 20, alignment: .top)
            .contentShape(.rect)
            .gesture(
                DragGesture()
                    .onChanged { pull = max(0, $0.translation.height) }
                    .onEnded { value in
                        if value.translation.height > Self.pullToClose {
                            drawer.close()
                        } else {
                            withAnimation(.snappy) { pull = 0 }
                        }
                    }
            )
            .accessibilityHidden(true)
    }
}

/// The top of a passport drawer: what it is counting, what it is, and the way
/// back out.
///
/// Shared so the two drawers open the same way — an X in the corner rather
/// than a Done in a toolbar, because neither of them is asking the reader to
/// decide anything.
struct PassportSheetHeader: View {
    @Environment(\.dismiss) private var dismiss
    /// Set where the drawer is drawn beside the Duo's fold rather than
    /// presented: there `dismiss` would take the whole Passport off the stack.
    @Environment(\.closesPassportDrawer) private var close
    /// Whether the panel is out of sight (``PassportDrawerPanel``), where
    /// Escape is not the X's: it is there still, and Escape would put away a
    /// drawer nobody can see.
    @Environment(\.passportDrawerIsTucked) private var isTucked

    let eyebrow: Text
    let title: Text

    init(eyebrow: Text, title: Text) {
        self.eyebrow = eyebrow
        self.title = title
    }

    init(eyebrow: Text, title: LocalizedStringKey) {
        self.init(eyebrow: eyebrow, title: Text(title))
    }

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                eyebrow
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                title
                    .font(.system(size: 24, weight: .bold))
            }
            Spacer(minLength: 12)
            Button { if let close { close() } else { dismiss() } } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .glassBackground(in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .keyboardShortcut(isTucked ? nil : .cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 14)
    }
}

/// A See All, under the rows it opens more of rather than beside a heading,
/// as Flighty's Show More stands under its list — so a card's header holds
/// its Share alone. Left out of the card drawn as a picture.
private struct PassportSeeAll: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { SeeAllLabel() }
            .buttonStyle(.plain)
            .leftOutOfPassportImage()
    }
}

/// A ranked row's way to its performer or hall — and in a card drawn as a
/// picture, the row alone: a link outside a stack draws as one turned off.
struct PassportRowLink<Value: Hashable, Label: View>: View {
    @Environment(\.drawsPassportImage) private var isImage
    let value: Value
    @ViewBuilder let label: Label

    var body: some View {
        if isImage {
            label
        } else {
            NavigationLink(value: value) { label.opensPassportRow() }
                .buttonStyle(.plain)
        }
    }
}

extension View {
    /// A row of a card that opens what it names: the chevron every other row
    /// in the app has, without which a line of figures with a bar under it
    /// reads as a chart. Not in a card drawn as a picture.
    func opensPassportRow() -> some View {
        HStack(spacing: 10) {
            self
            RowChevron().leftOutOfPassportImage()
        }
        .contentShape(.rect)
    }
}

/// One row of a ranked list: who or where, how many, and how much of the
/// library that is.
///
/// Its own type rather than a method on the screen because the card and the
/// full list behind its See All both draw it, and they are the two things most
/// likely to drift.
struct PassportRankRow: View {
    @PlaceNaming private var places

    let row: PassportStats.Ranking
    /// The highest count in the list, which is what the bar is drawn against.
    let most: Int
    /// The whole slice, which is what the share is taken of.
    let total: Int
    let tint: Color
    /// Shown for performers and not for halls: "18 of your 128 events" is worth
    /// saying about somebody the reader follows, where a hall's share of the
    /// library is not a thing anybody asks.
    let showsShare: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: row.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(row.count.formatted())
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                if showsShare, total > 0 {
                    Text((Double(row.count) / Double(total)).formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
            }
            PassportBar(fraction: Double(row.count) / Double(most), fill: tint.gradient)
            if let prefecture = row.detail {
                places.name(ofPrefecture: prefecture)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// One event the reader applied for: how each round went, its dots in the
/// order the sale ran them, how many times, and how that stands against the
/// hardest they ever tried for a seat.
private struct PassportLotteryRow: View {
    /// Which clock the day and times are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue
    let row: LotteryListRow
    /// The most entries in the list, which is what the bar is drawn against.
    let most: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(verbatim: row.event.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .titleLines()
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                LotteryDots(rounds: row.rounds)
                Text("^[\(row.entries) time](inflect: true)",
                     comment: "On the Passport: how many times the reader applied in an event's lotteries.")
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.trackTicket)
                    .lineLimit(1)
                    .fixedSize()
            }
            PassportBar(fraction: Double(row.entries) / Double(most), fill: Color.trackTicket.gradient)
            Text(verbatim: "\(row.event.shown(on: timeDisplay).dayLine) · \(row.event.venue)")
                .font(.system(size: 11.5))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        // The gaps between the three lines are part of the row, so a tap
        // between the bar and the date opens the event rather than nothing.
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// One event in a list of the lottery card's: how many times it was applied
/// for and how each round went — every round, under Top Lottery Entries, or
/// the rounds a row of By Round, By Seat or Entries to Win counted, behind
/// that row.
private struct LotteryListRow: Identifiable {
    let event: Event
    let entries: Int
    /// Each round's choices, a round apart from the next.
    let rounds: [[LotteryOutcome]]

    var id: Event.ID { event.id }

    /// Marked choice by choice (``PassportStats/choiceMarks(of:)``).
    init(_ lottery: PassportStats.Lottery) {
        event = lottery.event
        entries = lottery.entries
        rounds = lottery.choices.map { $0.map(LotteryOutcome.init) }
    }

    /// One of the events behind a row of By Round, By Seat or Entries to
    /// Win, marked choice by choice as that row counts them.
    init(_ counted: PassportStats.LotteryEvent) {
        event = counted.event
        entries = counted.entries
        rounds = counted.choices.map { $0.map(LotteryOutcome.init) }
    }
}

/// What the dots and the number on a row of events applied for are
/// (``PassportLotteryRow``), over the rows: every colour that is among them.
private struct LotteryRowsLegend: View {
    let rows: [LotteryListRow]

    var body: some View {
        let shown = Set(rows.lazy.flatMap { $0.rounds.joined() })
        let kinds = [LotteryOutcome.won, .otherSeat, .lost, .unknown].filter(shown.contains)
        FlowLayout(spacing: 14, lineSpacing: 6) {
            ForEach(kinds, id: \.self) { LotteryLegendItem(kind: $0, label: $0.label, count: nil) }
            Text("Number: times applied",
                 comment: "A legend on the Passport, after a dot for Won and one for Lost: what the number at the end of each row is.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}

/// How an event's lotteries went, round by round in the order the sale ran
/// them, drawn as `Eventrail v4.dc.html` draws its dots: filled, in the
/// colours of the legend over them.
///
/// A dot is a choice. Under Top Lottery Entries and By Round: each choice
/// before the one won grey, the one won green, nothing after it, so a seat
/// won with the first choice is one green dot. Under By Seat the same,
/// save that a choice won in a lower class than the row's is pale green.
///
/// A hairline between one round's dots and the next's: run together, an S
/// seat lost in one round and S then General asked for in the next read as
/// one round of three choices, and the round lost looked missing.
private struct LotteryDots: View {
    let rounds: [[LotteryOutcome]]

    var body: some View {
        HStack(spacing: 5) {
            ForEach(rounds.indices, id: \.self) { round in
                if round > 0 {
                    Capsule()
                        .fill(.tertiary)
                        .frame(width: 1, height: 10)
                }
                HStack(spacing: 3) {
                    ForEach(rounds[round].indices, id: \.self) { index in
                        Circle()
                            .fill(rounds[round][index].color)
                            .frame(width: 7, height: 7)
                    }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(LotteryOutcome.summary(of: Array(rounds.joined())))
    }
}

/// A list of the card's events: every event the reader wrote a lottery round
/// on, behind Top Lottery Entries' See All, most applications first — or the
/// events behind one row of By Round or By Seat, newest first, or of Entries
/// to Win, most applications first, each with only the rounds that row
/// counted.
///
/// No stack inside this one, unlike ``PassportRankingSheet``: a row here is a
/// event rather than a name, and the card it came from does not open one
/// either.
private struct PassportLotterySheet: View {
    let title: Text
    let eyebrow: Text
    let rows: [LotteryListRow]

    var body: some View {
        let most = max(1, rows.map(\.entries).max() ?? 1)

        PassportEventDrawer(eyebrow: eyebrow, title: title) { open in
            VStack(alignment: .leading, spacing: 13) {
                LotteryRowsLegend(rows: rows)
                ForEach(rows) { row in
                    Button { open(row.event) } label: {
                        PassportLotteryRow(row: row, most: most).opensPassportRow()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .panel(cornerRadius: 28)
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }
}

// MARK: - How the lotteries went

/// How the reader's lotteries went, as `Eventrail v4.dc.html` draws the card:
/// the win rate over every round drawn and how the rounds went, how many
/// rounds and applications that was and how many rounds a win took — then the
/// same rounds by the round of the sale and by the class of seat asked for,
/// how many applications a win took in each class it was won in, and the
/// events applied for hardest.
///
/// Counted from what the reader wrote on each event's rounds, and over the
/// lotteries alone (``LotteryEntry/isLottery``): a first-come round is a seat
/// got, not a draw. Every rate is out of the rounds whose result was written
/// down, and says so; a round left without one is No Result, the ticket
/// sheet's own word for a lottery still pending once its event is over, and
/// is drawn apart from a loss rather than read as one.
private struct PassportLotteryCard: View {
    let stats: PassportStats
    /// How many of the events applied for hardest the card shows.
    let limit: Int
    /// Whether the card stops at the rate and how the rounds went, as a
    /// year's picture draws it.
    var isBrief = false
    /// The list of events open over the card, if any — held by the Passport,
    /// which draws it (``drawer(_:stats:)``): the card is made again as the
    /// Duo opens and folds, and an open list held here went with it.
    @Binding var openList: LotteryList?
    /// Opens the card as a picture (``PassportShareSheet``).
    let share: () -> Void
    let open: (Event) -> Void

    /// What a list of events behind the card holds.
    enum LotteryList: Identifiable, Hashable {
        /// Every event applied for, behind Top Lottery Entries' See All.
        case top
        /// The events behind a row of By Round, by the round as written.
        case round(String)
        /// The events behind a row of By Seat, by the class as written.
        case seat(String)
        /// The events won in a class, behind a row of Entries to Win.
        case wins(String)

        var id: Self { self }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Lottery Entries") {
                PassportShareButton(action: share)
            }
            headline
            outcomes
            if !isBrief {
                readings
                if !stats.lotteryRounds.isEmpty { byRound }
                if !stats.lotterySeats.isEmpty { bySeat }
                if !stats.winTypes.isEmpty { entriesToWin }
                topEntries
            }
        }
        .padding(16)
        .panel(cornerRadius: 28)
    }

    /// The list of events behind the card, as the Passport opens it.
    @ViewBuilder
    static func drawer(_ list: LotteryList, stats: PassportStats) -> some View {
        switch list {
        case .top:
            PassportLotterySheet(title: Text("Top Lottery Entries"),
                                 eyebrow: Text("^[\(stats.topLotteries.count) event](inflect: true) recorded"),
                                 rows: stats.topLotteries.map(LotteryListRow.init))
        case .round(let round):
            let rows = (stats.roundEvents[round] ?? []).map(LotteryListRow.init)
            PassportLotterySheet(title: Self.roundName(round),
                                 eyebrow: Text("^[\(rows.count) event](inflect: true)"), rows: rows)
        case .seat(let seatClass):
            let rows = (stats.seatEvents[seatClass] ?? []).map(LotteryListRow.init)
            PassportLotterySheet(title: SeatStyle.styles(for: stats)[seatClass].label,
                                 eyebrow: Text("^[\(rows.count) event](inflect: true)"), rows: rows)
        case .wins(let seatClass):
            let rows = (stats.winTypes.first { $0.seatClass == seatClass }?.wins ?? [])
                .map(LotteryListRow.init)
            PassportLotterySheet(title: SeatStyle.styles(for: stats)[seatClass].label,
                                 eyebrow: Text("^[\(rows.count) event](inflect: true)"), rows: rows)
        }
    }

    /// A round of the sale as the reader reads it, and Unspecified for the
    /// rounds that name none.
    private static func roundName(_ round: String) -> Text {
        round.isEmpty ? Text("Unspecified") : Text(verbatim: LotteryRound.label(of: round))
    }

    /// A row of By Round or By Seat, opening the events it counted.
    private func listing(_ list: LotteryList, @ViewBuilder row: () -> some View) -> some View {
        Button { openList = list } label: { row().opensPassportRow() }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Shows the events counted here"))
    }

    /// The win rate, large, and what it was out of beside it.
    private var headline: some View {
        let tally = stats.lotteryTally
        return HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Win Rate")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                LotteryRate(rate: tally.winRate, size: 36)
                if let change = stats.comparison?.winRate { PassportChangeLabel(change: change) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 3) {
                Text("of ^[\(tally.drawn) drawn round](inflect: true)")
                Text("across ^[\(stats.drawnLotteryEvents) event](inflect: true)")
            }
            .font(.system(size: 11.5))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    /// Every round in one bar, won against lost, and the count of each.
    private var outcomes: some View {
        let tally = stats.lotteryTally
        var kinds: [(LotteryOutcome, Int)] = [(.won, tally.won), (.lost, tally.lost)]
        if tally.unknown > 0 { kinds.append((.unknown, tally.unknown)) }
        return VStack(alignment: .leading, spacing: 10) {
            PassportSplitBar(parts: kinds.map { .init(count: $0.1, color: $0.0.color) }, height: 10)
            FlowLayout(spacing: 16, lineSpacing: 6) {
                ForEach(kinds, id: \.0) { kind, count in
                    LotteryLegendItem(kind: kind, label: kind.label, count: count)
                }
            }
        }
    }

    /// The readings under the rate, and how many rounds a win took in a
    /// sentence: over the events won alone, which a figure beside the other
    /// two could not say.
    private var readings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                reading(Text(stats.lotteryTally.rounds.formatted()), label: "Rounds", isFirst: true)
                reading(Text(stats.lotteryEntries.formatted()), label: "Entries", isFirst: false)
            }
            if let rounds = stats.roundsToWin {
                Text("The events you won took \(rounds.formatted(.number.precision(.fractionLength(1)))) rounds on average",
                     comment: "On the Passport's lottery card: how many rounds of the sale it took to win, averaged over the events a round was won for.")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 14)
        .overlay(alignment: .top) { Divider() }
    }

    private func reading(_ value: Text, label: LocalizedStringKey, isFirst: Bool) -> some View {
        passportReading(value, label: label)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, isFirst ? 0 : 14)
    }

    /// Each round of a sale, in the order a sale runs them.
    private var byRound: some View {
        section(spacing: 13) {
            Text("By Round")
                .font(.system(size: 15.5, weight: .bold))
            ForEach(stats.lotteryRounds) { round in
                let tally = round.tally
                listing(.round(round.round)) {
                    LotteryTallyRow(
                        rate: tally.winRate,
                        parts: [(.won, tally.won), (.lost, tally.lost), (.unknown, tally.unknown)]
                    ) {
                        Self.roundName(round.round)
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                    } line: {
                        LotteryLine.join([
                            Text("^[\(tally.rounds) round](inflect: true)"),
                            Text("\(tally.won) won"),
                        ] + (tally.unknown > 0 ? [Text("\(tally.unknown) no result")] : []))
                    }
                }
            }
        }
    }

    /// Each class of seat asked for, won in it against won in another.
    private var bySeat: some View {
        // Each kind only where a seat has some: General is never an other
        // seat, and a library that won only the classes it asked for has none.
        let hasOther = stats.lotterySeats.contains { $0.otherSeat > 0 }
        let hasUnknown = stats.lotterySeats.contains { $0.unknown > 0 }
        let kinds: [LotteryOutcome] = [.won] + (hasOther ? [.otherSeat] : []) + [.lost]
            + (hasUnknown ? [.unknown] : [])
        return section(spacing: 13) {
            VStack(alignment: .leading, spacing: 4) {
                Text("By Seat")
                    .font(.system(size: 15.5, weight: .bold))
                if stats.hasRankedChoices && stats.namedWins > 0 {
                    Text("First choice won \(stats.firstChoiceWins) of ^[\(stats.namedWins) win](inflect: true)")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                FlowLayout(spacing: 14, lineSpacing: 6) {
                    ForEach(kinds, id: \.self) { kind in
                        LotteryLegendItem(kind: kind, label: kind == .won ? "This seat" : kind.label, count: nil)
                    }
                }
                .padding(.top, 4)
            }
            // Badged and named as the spending card's classes are, from the
            // same styles, so an S seat is the same red letter on both.
            let styles = SeatStyle.styles(for: stats)
            ForEach(stats.lotterySeats) { seat in
                let style = styles[seat.seatClass]
                listing(.seat(seat.seatClass)) {
                    LotteryTallyRow(
                        rate: seat.winRate,
                        parts: [(.won, seat.won), (.otherSeat, seat.otherSeat), (.lost, seat.lost),
                                (.unknown, seat.unknown)],
                        badge: SeatBadge(style: style)
                    ) {
                        style.label
                            .font(Font(SeatBadge.nameFont))
                            .lineLimit(1)
                    } line: {
                        LotteryLine.join([
                            Text("^[\(seat.rounds) round](inflect: true)"),
                            Text("\(seat.won) won"),
                        ] + (seat.otherSeat > 0 ? [Text("\(seat.otherSeat) other seat")] : [])
                          + (seat.unknown > 0 ? [Text("\(seat.unknown) no result")] : []))
                    }
                }
            }
        }
    }

    /// How many applications a win took, as the spending card's By Ticket
    /// Type draws what a seat cost: one bar split by how many wins each class
    /// took, then each class with its spread on one scale and its average
    /// marked on it.
    private var entriesToWin: some View {
        let styles = SeatStyle.styles(for: stats)
        let scale = stats.entriesToWinScale
        return section(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Entries to Win")
                    .font(.system(size: 15.5, weight: .bold))
                if let average = stats.entriesToWin {
                    Text("\(average.formatted(.number.precision(.fractionLength(1)))) entries on average, over ^[\(stats.lotteryWins) event](inflect: true) won",
                         comment: "Under Entries to Win on the Passport: how many applications a win took, and how many events were won.")
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            PassportShareBar(parts: stats.winTypes.map {
                PassportShareBar.Part(count: $0.count, color: styles[$0.seatClass].color)
            })

            ForEach(stats.winTypes) { type in
                listing(.wins(type.seatClass)) {
                    PassportWinTypeRow(type: type, style: styles[type.seatClass],
                                       total: stats.lotteryWins,
                                       scale: scale.map { Double($0.lowerBound) ... Double($0.upperBound) })
                }
            }

            if let scale {
                PassportScaleEnds {
                    Text("^[\(scale.lowerBound) entry](inflect: true)")
                    Spacer(minLength: 8)
                    Text("^[\(scale.upperBound) entry](inflect: true)")
                }
            }
        }
    }

    /// The events applied for hardest, and a See All to the rest under them.
    private var topEntries: some View {
        let rows = Array(stats.topLotteries.prefix(limit))
        let most = max(1, rows.first?.entries ?? 1)
        return section(spacing: 11) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Top Lottery Entries")
                    .font(.system(size: 15.5, weight: .bold))
                LotteryRowsLegend(rows: rows.map(LotteryListRow.init))
            }
            ForEach(rows) { row in
                // A row is the event it names, the way the extremes in the
                // time card and the ranked cards below are: the whole line is
                // the target.
                Button { open(row.event) } label: {
                    PassportLotteryRow(row: LotteryListRow(row), most: most).opensPassportRow()
                }
                .buttonStyle(.plain)
            }
            if stats.topLotteries.count > limit {
                PassportSeeAll { openList = .top }
            }
        }
    }

    /// A part of the card ruled off from the one above it.
    private func section(spacing: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: spacing, content: content)
            .padding(.top, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Divider() }
    }
}

/// What a lottery round came to, as the lottery card counts it, and the
/// colour it is drawn in: green for a win, as a round won is drawn everywhere
/// else (``TicketRoundText/tint(of:)-(TicketRound)``), grey for a loss, and
/// next to nothing for a round nobody wrote a result on.
private enum LotteryOutcome: Hashable {
    case won
    /// Won, in a lower class the round asked for — only By Seat says this.
    case otherSeat
    case lost
    case unknown

    init(_ outcome: PassportStats.RoundOutcome) {
        switch outcome {
        case .won: self = .won
        case .otherSeat: self = .otherSeat
        case .lost: self = .lost
        case .noResult: self = .unknown
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .won: "Won"
        case .otherSeat: "Other seat"
        case .lost: "Lost"
        case .unknown: "No Result"
        }
    }

    var color: Color {
        switch self {
        case .won: .trackAttended
        case .otherSeat: .trackAttended.opacity(0.3)
        case .lost: Color(.systemGray3)
        case .unknown: .primary.opacity(0.12)
        }
    }

    /// The dots of ``LotteryDots`` said aloud: how many of each.
    static func summary(of outcomes: [LotteryOutcome]) -> Text {
        func count(_ kind: LotteryOutcome) -> Int { outcomes.filter { $0 == kind }.count }
        let won = count(.won), other = count(.otherSeat), lost = count(.lost), unknown = count(.unknown)
        return LotteryLine.join([
            won > 0 ? Text("\(won) won") : nil,
            other > 0 ? Text("\(other) other seat") : nil,
            lost > 0 ? Text("\(lost) lost") : nil,
            unknown > 0 ? Text("\(unknown) no result") : nil,
        ].compactMap { $0 })
    }
}

/// The lines under a lottery card's rows, run together.
private enum LotteryLine {
    static func join(_ parts: [Text]) -> Text {
        guard let first = parts.first else { return Text(verbatim: "") }
        return parts.dropFirst().reduce(first) { Text("\($0) · \($1)") }
    }
}

/// A win rate, in the green of a win — a dash where nothing was drawn.
private struct LotteryRate: View {
    let rate: Double?
    let size: CGFloat

    var body: some View {
        Group {
            if let rate {
                Text(rate.formatted(.percent.precision(.fractionLength(0))))
            } else {
                Text(verbatim: "–")
            }
        }
        .font(.system(size: size, weight: .bold))
        .kerning(-size * 0.03)
        .monospacedDigit()
        .foregroundStyle(Color.trackAttended)
        .lineLimit(1)
        .fixedSize()
    }
}

/// One colour of a lottery bar named: its dot, its name and, where the bar
/// is the card's own, how many.
private struct LotteryLegendItem: View {
    let kind: LotteryOutcome
    let label: LocalizedStringKey
    let count: Int?

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(kind.color)
                .frame(width: 7, height: 7)
            Text(label)
                .foregroundStyle(.secondary)
            if let count {
                Text(count.formatted())
                    .fontWeight(.bold)
                    .monospacedDigit()
            }
        }
        .font(.system(size: count == nil ? 11 : 11.5, weight: .medium))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// One round of a sale or one class of seat: its name and what it came to,
/// the rate beside them, and the rounds as one bar under them.
private struct LotteryTallyRow<Badge: View, Name: View>: View {
    let rate: Double?
    let parts: [(LotteryOutcome, Int)]
    let badge: Badge
    let name: Name
    let line: Text

    init(rate: Double?, parts: [(LotteryOutcome, Int)], badge: Badge,
         @ViewBuilder name: () -> Name, line: () -> Text) {
        self.rate = rate
        self.parts = parts
        self.badge = badge
        self.name = name()
        self.line = line()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Centred on the name and the line under it, which it heads
            // together, as the spending card centres its own.
            HStack(spacing: 8) {
                badge
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        name
                        line
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    LotteryRate(rate: rate, size: 15)
                }
            }
            PassportSplitBar(parts: parts.map { .init(count: $0.1, color: $0.0.color) }, height: 6)
        }
        .accessibilityElement(children: .combine)
    }
}

extension LotteryTallyRow where Badge == EmptyView {
    init(rate: Double?, parts: [(LotteryOutcome, Int)],
         @ViewBuilder name: () -> Name, line: () -> Text) {
        self.init(rate: rate, parts: parts, badge: EmptyView(), name: name, line: line)
    }
}

/// A count split into its parts, each a capsule of its own two points from
/// the next, as the lottery card draws how its rounds went. A part with
/// nothing in it is left out, and every other one is at least a dot wide.
private struct PassportSplitBar: View {
    struct Part {
        let count: Int
        let color: Color
    }

    let parts: [Part]
    let height: CGFloat

    var body: some View {
        let shown = parts.filter { $0.count > 0 }
        GeometryReader { proxy in
            let gaps = CGFloat(max(0, shown.count - 1)) * 2
            let free = max(0, proxy.size.width - gaps - CGFloat(shown.count) * 4)
            let total = CGFloat(max(1, shown.reduce(0) { $0 + $1.count }))
            HStack(spacing: 2) {
                ForEach(shown.indices, id: \.self) { index in
                    Capsule()
                        .fill(shown[index].color)
                        .frame(width: 4 + free * CGFloat(shown[index].count) / total)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - What the reader paid

/// What the reader paid for the events they went to, and for which seats.
///
/// Counted, like the lottery card, from something they typed: every figure is
/// over the events a price was written on — ``PassportStats/tickets`` — and a
/// event left blank is left out rather than read as free. What applying cost
/// is counted with them or not, as the chip beside the total says
/// (``LotteryCostChip``).
///
/// In one currency, chosen from the menu in its corner: the reader's default
/// as it opens, and any other for as long as the screen is up. A ticket paid
/// in another is converted at today's rates, and the card says which day's;
/// where every ticket was paid in one currency, each figure also says what it
/// was in that one, small under it.
///
/// Its own type, as the events card is, because the seat-type filter over its
/// two ends is state of its own — and, like the cadence there, deliberately
/// not remembered between visits.
private struct PassportSpendingCard: View {
    let stats: PassportStats
    /// The currency the card adds up in.
    @Binding var currency: String
    /// Settings' — marked Default in the menu.
    let defaultCurrency: String
    /// Whether the card stops at the total and the readings under it, as a
    /// year's picture draws it.
    var isBrief = false
    /// The class the dearest and cheapest are read over; nil for every ticket.
    /// Held by the Passport with the list below, for the reason the lottery
    /// card's list is.
    @Binding var seatFilter: String?
    /// The list of tickets open over the card, if any — drawn by the Passport
    /// (``drawer(_:stats:seatFilter:)``).
    @Binding var openList: TicketList?
    /// Opens the card as a picture (``PassportShareSheet``).
    let share: () -> Void
    /// Opens an event on the screen's own event sheet.
    let open: (Event) -> Void

    /// Whether the card is drawn as a picture to share — see ``chips(_:)``.
    @Environment(\.drawsPassportImage) private var isImage

    /// What a list of tickets behind the card holds, and the order it runs in.
    enum TicketList: Identifiable, Hashable {
        /// Every ticket under the chips, from the end whose See All opened
        /// it: dearest first under Highest, cheapest first under Lowest.
        case highest, lowest
        /// Every ticket of one class, dearest first — a row under By Ticket
        /// Type, tapped.
        case seatClass(String)

        var id: Self { self }
    }

    /// The chosen class, unless the year filter has just taken it away
    /// underneath the reader.
    private var filter: String? { Self.filter(seatFilter, in: stats) }

    /// The tickets the two ends are read off, dearest first.
    private var filtered: [PassportStats.Ticket] { Self.tickets(of: stats, in: filter) }

    private static func filter(_ seatFilter: String?, in stats: PassportStats) -> String? {
        stats.ticketTypes.contains { $0.seatClass == seatFilter } ? seatFilter : nil
    }

    private static func tickets(of stats: PassportStats, in filter: String?) -> [PassportStats.Ticket] {
        guard let filter else { return stats.tickets }
        return stats.tickets.filter { $0.seatClass == filter }
    }

    var body: some View {
        let styles = SeatStyle.styles(for: stats)
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Ticket Spending", caption: caption) {
                HStack(spacing: 8) {
                    // Left out of the picture: the figures name their
                    // currency already.
                    currencyMenu
                        .leftOutOfPassportImage()
                    PassportShareButton(action: share)
                }
            }

            if !stats.tickets.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 12) {
                        headline
                        if stats.hasLotteryCost {
                            Spacer(minLength: 0)
                            LotteryCostChip()
                                .leftOutOfPassportImage()
                        }
                    }
                    if let change = stats.comparison?.spending { PassportChangeLabel(change: change) }
                }

                // Each at its own width with equal gaps between, rather than
                // in quarters: a count of tickets is a digit or two and a
                // price is seven characters, so equal columns left a hole
                // after the count and the three prices all but touching.
                HStack(alignment: .top, spacing: 0) {
                    passportReading(Text(stats.tickets.count.formatted()), label: "Tickets")
                    Spacer(minLength: 12)
                    PassportPriceReading(value: money(stats.averageTicketPrice),
                                         paid: paid(stats.averagePaid), label: "Avg. Price")
                    Spacer(minLength: 12)
                    PassportPriceReading(value: money(stats.highestTicketPrice),
                                         paid: paid(stats.tickets.first?.paid), label: "Highest")
                    Spacer(minLength: 12)
                    PassportPriceReading(value: money(stats.lowestTicketPrice),
                                         paid: paid(stats.tickets.last?.paid), label: "Lowest")
                }

                if !isBrief {
                    types(styles)
                    // Two tickets before there are two ends, for the reason
                    // the time card waits for two timed events.
                    if stats.tickets.count >= 2 { extremes(styles) }
                }
            } else if stats.hasLotteryCost {
                LotteryCostChip()
                    .leftOutOfPassportImage()
            }
        }
        .padding(16)
        .panel(cornerRadius: 28)
    }

    /// The list of tickets behind the card, as the Passport opens it.
    @ViewBuilder
    static func drawer(_ list: TicketList, stats: PassportStats, seatFilter: String?) -> some View {
        let styles = SeatStyle.styles(for: stats)
        let filter = Self.filter(seatFilter, in: stats)
        let filtered = Self.tickets(of: stats, in: filter)
        switch list {
        case .highest:
            PassportTicketSheet(tickets: filtered, title: Text("Highest Price"),
                                currency: stats.currency, styles: styles,
                                seatType: filter.map { styles[$0].label })
        case .lowest:
            // Reversed rather than sorted again, so the first row is the
            // one the card shows as the cheapest, ties and all.
            PassportTicketSheet(tickets: filtered.reversed(), title: Text("Lowest Price"),
                                currency: stats.currency, styles: styles,
                                seatType: filter.map { styles[$0].label })
        case .seatClass(let seatClass):
            // Every ticket of the class whatever the chips say: the row
            // tapped is the slice's, not the filtered ends'.
            PassportTicketSheet(tickets: stats.tickets.filter { $0.seatClass == seatClass },
                                title: styles[seatClass].label,
                                currency: stats.currency, styles: styles, seatType: nil)
        }
    }

    /// What the figures were counted over, where that is not simply every
    /// ticket in the currency they were paid in: the tickets left out for
    /// want of a rate, or else, where the tickets were paid in several
    /// currencies, the day of the rates they were converted at.
    ///
    /// Not that day where they were all paid in one: there the card converts
    /// in every currency but that one, and a line that came and went with the
    /// menu would move everything under it. Paid in several, the card converts
    /// whichever currency it is read in, so the line stays put.
    private var caption: Text? {
        if stats.unconvertedTickets > 0 {
            if ExchangeRates.shared.isReading { return Text("Getting exchange rates…") }
            return Text("^[\(stats.unconvertedTickets) ticket](inflect: true) not counted — no exchange rate yet")
        }
        guard stats.isConverted, stats.paidCurrency == nil else { return nil }
        return exchangeRatesLine()
    }

    /// The currency the card adds up in, as a capsule in the header's corner
    /// that opens the menu of them — see ``CurrencyChoices``.
    private var currencyMenu: some View {
        Menu {
            CurrencyChoices(selection: $currency, defaultCurrency: defaultCurrency)
        } label: {
            HStack(spacing: 5) {
                Text(verbatim: currency)
                    .font(.system(size: 14, weight: .semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
            .passportHeaderCapsule()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Currency"))
        .accessibilityValue(Text(verbatim: Currencies.name(of: currency)))
        .sensoryFeedback(.selection, trigger: currency)
    }

    /// The total, its symbol dimmed beside it the way the time card dims its
    /// units after — and, where it was all paid in another currency, what it
    /// came to there.
    private var headline: some View {
        let parts = Currencies.parts(whole: stats.ticketSpending, in: stats.currency)
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                if !parts.before.isEmpty { symbol(parts.before) }
                Text(verbatim: parts.figures)
                    .font(.system(size: 40, weight: .bold))
                    .kerning(-1.4)
                    .monospacedDigit()
                if !parts.after.isEmpty { symbol(parts.after) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .layoutPriority(1)
            if stats.showsPaid, let paid = stats.paidSpending {
                Text(verbatim: paid.formatted)
                    .font(.system(size: 15, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: money(stats.ticketSpending)))
    }

    private func symbol(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 24, weight: .bold))
            .foregroundStyle(.secondary)
    }

    private func money(_ amount: Double?) -> String {
        amount.map { Currencies.format(whole: $0, in: stats.currency) } ?? "—"
    }

    /// A figure as it was paid, where the card offers those at all.
    private func paid(_ money: Money?) -> String? {
        guard stats.showsPaid, let money else { return nil }
        return money.formatted
    }

    private func paid(_ amount: Double?) -> String? {
        guard stats.showsPaid, let amount, let code = stats.paidCurrency else { return nil }
        return Currencies.format(whole: amount, in: code)
    }

    // MARK: By the class of seat

    /// Where the money went: one bar split by how many tickets each class
    /// took, then each class with what it cost on one scale, so an S seat and
    /// a general seat can be read against each other.
    private func types(_ styles: SeatStyles) -> some View {
        let axis = priceAxis
        return VStack(alignment: .leading, spacing: 14) {
            Text("By Ticket Type")
                .font(.system(size: 15.5, weight: .bold))

            PassportShareBar(parts: stats.ticketTypes.map {
                PassportShareBar.Part(count: $0.count, color: styles[$0.seatClass].color)
            })

            // Each opens its own tickets. The range's ⓘ inside a row is a
            // button of its own and keeps its tap.
            ForEach(stats.ticketTypes) { type in
                Button { openList = .seatClass(type.seatClass) } label: {
                    PassportTicketTypeRow(type: type, style: styles[type.seatClass],
                                          total: stats.tickets.count, axis: axis,
                                          currency: stats.currency, showsPaid: stats.showsPaid)
                        .opensPassportRow()
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Shows the tickets of this type"))
            }

            if let axis {
                PassportScaleEnds {
                    Text(verbatim: money(axis.lowerBound))
                    if let cheapest = paid(stats.tickets.last?.paid) {
                        Text(verbatim: cheapest)
                    }
                    Spacer(minLength: 8)
                    if let dearest = paid(stats.tickets.first?.paid) {
                        Text(verbatim: dearest)
                    }
                    Text(verbatim: money(axis.upperBound))
                }
            }
        }
        .padding(.top, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Divider() }
    }

    /// The cheapest ticket to the dearest, which every class's range is drawn
    /// on. Nil where every ticket cost the same: a scale with one point on it
    /// puts every dot in one place and says nothing the averages do not.
    private var priceAxis: ClosedRange<Double>? {
        guard let lowest = stats.lowestTicketPrice, let highest = stats.highestTicketPrice,
              highest > lowest else { return nil }
        return lowest ... highest
    }

    // MARK: The dearest and the cheapest

    private func extremes(_ styles: SeatStyles) -> some View {
        let tickets = filtered
        let isHeaded = stats.ticketTypes.count > 1
        return VStack(alignment: .leading, spacing: 14) {
            if isHeaded { chips(styles) }

            if let dearest = tickets.first {
                end(tickets.count > 1 ? "Highest Price" : "Price", opening: .highest,
                    ticket: dearest, of: tickets, styles: styles, isHeaded: isHeaded)
            }
            if tickets.count > 1, let cheapest = tickets.last {
                end("Lowest Price", opening: .lowest, ticket: cheapest, of: tickets, styles: styles,
                    isHeaded: isHeaded)
                    .padding(.top, 14)
                    .overlay(alignment: .top) { Divider() }
            }
        }
        .padding(.top, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Divider() }
    }

    /// Tinted rather than filled, as the cadence chips on the events card are,
    /// and each with its class's dot so a chip reads as the row above it.
    ///
    /// With a heading of their own over both ends, since those two are what
    /// they narrow and not the ranges above: beside it, or under it where the
    /// two have no room together, scrolling sideways where the chips alone have
    /// none. Wrapped onto a second line, as it was, one chip sat alone under
    /// the others.
    ///
    /// In the card drawn as a picture, the chip that is on and nothing else:
    /// it says what the two ends are read over, and a row that scrolled
    /// comes out blank in a picture.
    private func chips(_ styles: SeatStyles) -> some View {
        let title = Text("Highest and Lowest Prices", comment: "On the Passport's Ticket Spending, over the dearest and the cheapest ticket and the classes of seat they can be narrowed to.")
            .font(.system(size: 15.5, weight: .bold))
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) {
                title.fixedSize()
                Spacer(minLength: 8)
                if isImage {
                    chip(filter, label: filter.map { styles[$0].label } ?? Text("All"),
                         color: filter.map { styles[$0].color } ?? .brandTint)
                } else {
                    chipRow(styles)
                }
            }
            VStack(alignment: .leading, spacing: 9) {
                title
                ScrollView(.horizontal) {
                    HStack(spacing: 6) { chipRow(styles) }
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func chipRow(_ styles: SeatStyles) -> some View {
        chip(nil, label: Text("All"), color: .brandTint)
        ForEach(stats.ticketTypes) { type in
            let style = styles[type.seatClass]
            chip(type.seatClass, label: style.label, color: style.color)
        }
    }

    private func chip(_ seatClass: String?, label: Text, color: Color) -> some View {
        let isOn = filter == seatClass
        return Button {
            withAnimation(.snappy) { seatFilter = seatClass }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                label
                    .lineLimit(1)
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(isOn ? color : .secondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background {
                if isOn { Capsule().fill(color.opacity(0.15)) }
            }
            .contentShape(.capsule)
            // Whole, as the row was measured to fit: a stack hands a short
            // name less than it needs, and 一般席 was cut with room to spare.
            .fixedSize()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// One end of the filtered tickets — its name a step smaller under the
    /// heading the chips have (`isHeaded`) — with a See All to the rest of them
    /// under it once there are more than the two ends show.
    private func end(
        _ title: LocalizedStringKey, opening list: TicketList, ticket: PassportStats.Ticket,
        of tickets: [PassportStats.Ticket], styles: SeatStyles, isHeaded: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: isHeaded ? 8 : 11) {
            Text(title)
                .font(.system(size: isHeaded ? 12.5 : 15.5, weight: isHeaded ? .semibold : .bold))
                .foregroundStyle(isHeaded ? .secondary : .primary)
            Button { open(ticket.event) } label: {
                PassportTicketRow(ticket: ticket, currency: stats.currency,
                                  style: styles[ticket.seatClass])
                    .opensPassportRow()
            }
            .buttonStyle(.plain)
            if tickets.count > 2 {
                PassportSeeAll { openList = list }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One of the spending card's three prices, converted into the card's
/// currency — and, where every ticket was paid in one other currency, an ⓘ
/// beside it that opens what it was there.
///
/// A popover rather than a second line under the figure, so the card is the
/// same height in every currency it is read in: a line that came and went
/// with the menu moved everything below it.
private struct PassportPriceReading: View {
    let value: String
    /// As it was paid; nil where the card offers no such figure.
    let paid: String?
    let label: LocalizedStringKey

    /// Without its ⓘ in a card drawn as a picture, where nothing opens.
    @Environment(\.drawsPassportImage) private var isImage
    @State private var isShowingPaid = false

    var body: some View {
        if let paid, !isImage {
            Button { isShowingPaid = true } label: {
                passportReading(
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(verbatim: value)
                        Image(systemName: "info.circle")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    },
                    label: label)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isShowingPaid) {
                PassportPaidPopover(paid: paid)
            }
            .accessibilityHint(Text("Shows the price as it was paid"))
        } else {
            passportReading(Text(verbatim: value), label: label)
        }
    }
}

/// What a converted figure was as it was paid, opened from the ⓘ beside a
/// price or a range — and that it is that: a second figure alone could be a fee
/// or a total.
private struct PassportPaidPopover: View {
    let paid: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("In the currency paid", comment: "On the Passport, over a price before it was converted.")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Text(verbatim: paid)
                .font(.system(size: 15, weight: .bold))
                .monospacedDigit()
        }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .presentationCompactAdaptation(.popover)
    }
}

/// "At exchange rates of Oct 3" — the day of the rates every conversion on
/// the card was made at, or nil before any are held.
///
/// The day as Frankfurter names it, which is a date and not an instant: read
/// in the reader's own zone, the 3rd is the 2nd west of Greenwich.
private func exchangeRatesLine() -> Text? {
    guard let rates = ExchangeRates.shared.rates else { return nil }
    var day = Date.FormatStyle.dateTime.month(.abbreviated).day()
    day.timeZone = .gmt
    return Text("At exchange rates of \(rates.published.formatted(day))")
}

/// How the card draws one class of seat: its name in the reader's language,
/// the letter on its badge and its colour.
private struct SeatStyle {
    let label: Text
    let badge: Text
    let color: Color

    /// The tickets that name no class: a dash rather than a letter, and grey,
    /// since what they share is that nothing was written.
    static let unspecified = SeatStyle(label: Text("Unspecified"),
                                       badge: Text(verbatim: "–"),
                                       color: Color(.systemGray))

    /// A style for every class in the slice — the spending card's and the
    /// lottery card's alike, so the two draw a class the same way.
    ///
    /// The three classes a round's page offers keep one colour each whatever
    /// the year, so an S seat is the same red on every slice. A class the
    /// reader typed is named as typed, badged as ``SeatClass/badge(of:)`` has
    /// it, and given the next of the spare colours: the spending card's
    /// classes in the order it lists them first, so its colours do not move
    /// for the lottery card's, and then the classes only a lottery asked for.
    static func styles(for stats: PassportStats) -> SeatStyles {
        var styles: [String: SeatStyle] = [:]
        var spare = 0
        let classes = stats.ticketTypes.map(\.seatClass) + stats.lotterySeats.map(\.seatClass)
            + stats.winTypes.map(\.seatClass)
        for seatClass in classes where !seatClass.isEmpty && styles[seatClass] == nil {
            if let listed = SeatClass(rawValue: seatClass) {
                styles[seatClass] = SeatStyle(label: listed.label, badge: listed.badge,
                                              color: color(of: listed))
            } else {
                styles[seatClass] = SeatStyle(
                    label: Text(verbatim: seatClass),
                    badge: SeatClass.badge(of: seatClass) ?? Text(verbatim: "?"),
                    color: spareColors[spare % spareColors.count])
                spare += 1
            }
        }
        return SeatStyles(styles: styles)
    }

    private static func color(of seatClass: SeatClass) -> Color {
        switch seatClass {
        case .s: .favorite
        case .a: .trackTicket
        case .general: .brandTint
        }
    }

    private static let spareColors: [Color] = [.trackAttended, .indigo, .teal, .brown]
}

/// The styles of one slice's classes, read by the class as written.
private struct SeatStyles {
    let styles: [String: SeatStyle]

    subscript(seatClass: String) -> SeatStyle { styles[seatClass] ?? .unspecified }
}

/// A class of seat's badge: its letter on its colour.
///
/// At the largest of a few sizes that stands inside the circle, each drawn
/// whole: 一般 at a letter's size is exactly as wide as the circle, and left
/// to `minimumScaleFactor` it ran to the edges, or was cut to 一….
private struct SeatBadge: View {
    let style: SeatStyle

    /// The name it stands beside.
    static let nameFont = UIFont.systemFont(ofSize: 13.5, weight: .semibold)

    private static let sizes: [CGFloat] = [11, 10, 8.5, 6.5]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Self.sizes, id: \.self) { size in
                style.badge
                    .font(.system(size: size, weight: .bold))
                    .fixedSize()
            }
        }
        // White on the colour, and black on the dark one, as the map's
        // bubbles are.
        .foregroundStyle(Color(.systemBackground))
        .padding(.horizontal, 1.5)
        .frame(width: 22, height: 22)
        .background(style.color, in: .circle)
        .accessibilityHidden(true)
    }
}

/// How many tickets each class took, as one bar split between them.
private struct PassportShareBar: View {
    struct Part {
        let count: Int
        let color: Color
    }

    let parts: [Part]

    var body: some View {
        GeometryReader { proxy in
            // Every part gets a sliver first and shares the rest by count,
            // so a class with one ticket in a hundred is still in the bar.
            let gaps = CGFloat(max(0, parts.count - 1)) * 2
            let free = max(0, proxy.size.width - gaps - CGFloat(parts.count) * 4)
            let total = CGFloat(max(1, parts.reduce(0) { $0 + $1.count }))
            HStack(spacing: 2) {
                ForEach(parts.indices, id: \.self) { index in
                    Rectangle()
                        .fill(parts[index].color)
                        .frame(width: 4 + free * CGFloat(parts[index].count) / total)
                }
            }
        }
        .frame(height: 10)
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }
}

/// One class of seat: how many tickets, their share, and what they cost —
/// the spread on the card's one scale, with the average marked on it.
private struct PassportTicketTypeRow: View {
    let type: PassportStats.TicketType
    let style: SeatStyle
    /// Every ticket in the slice, which the share is taken of.
    let total: Int
    /// The scale the spread is drawn on; nil where there is none.
    let axis: ClosedRange<Double>?
    /// The currency the figures are in.
    let currency: String
    /// Whether every ticket was paid in one other currency, so the average
    /// can say what it was there and the range can open onto it.
    let showsPaid: Bool

    /// Whether the range as it was paid is open over the row.
    @State private var isShowingPaidRange = false
    /// Without its ⓘ in a card drawn as a picture, where nothing opens.
    @Environment(\.drawsPassportImage) private var isImage

    var body: some View {
        // The badge centred on everything it heads — the name, the spread
        // and the average — as the lottery card centres its own on the two
        // lines beside it.
        HStack(spacing: 8) {
            SeatBadge(style: style)
            details
        }
        .accessibilityElement(children: .combine)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            PassportTypeHeading(style: style, count: type.count, total: total)

            if let axis {
                PassportSpread(lowest: type.lowest, highest: type.highest, average: type.average,
                               axis: axis, color: style.color)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("Avg. \(Text(verbatim: money(type.average)).fontWeight(.semibold).foregroundStyle(.primary))")
                    if showsPaid, let paid = type.paidAverage {
                        Text(verbatim: Currencies.format(whole: paid.amount.doubleValue, in: paid.currency))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // Always, so the corner is never empty: a class whose tickets
                // all cost one price shows that price, which is its range.
                if showsPaid && !isImage { paidRangeButton } else { Text(verbatim: range) }
            }
            .font(.system(size: 11.5))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    /// The cheapest to the dearest, or the one price where they are one.
    private var range: String {
        type.highest > type.lowest ? "\(money(type.lowest))–\(money(type.highest))" : money(type.lowest)
    }

    private var paidRange: String {
        type.highest > type.lowest ? "\(type.lowestPaid.formatted)–\(type.highestPaid.formatted)"
                                   : type.lowestPaid.formatted
    }

    /// The range, with a tap that shows it as it was paid — too long a line
    /// to print beside the converted one in a row this narrow.
    private var paidRangeButton: some View {
        Button { isShowingPaidRange = true } label: {
            // On the text's baseline, as the prices' ⓘ is: centred, the
            // symbol hung below the line and the row grew in every currency
            // but the one its tickets were paid in.
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: range)
                Image(systemName: "info.circle")
                    .font(.system(size: 10, weight: .semibold))
            }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isShowingPaidRange) {
            PassportPaidPopover(paid: paidRange)
        }
        .accessibilityLabel(Text(verbatim: range))
        .accessibilityHint(Text("Shows the range as it was paid"))
    }

    private func money(_ amount: Double) -> String {
        Currencies.format(whole: amount, in: currency)
    }
}

/// One class of seat a lottery was won in: how many wins, their share, and
/// how many applications they took — the spread on the section's one scale,
/// with the average marked on it, as ``PassportTicketTypeRow`` draws a
/// class's prices.
private struct PassportWinTypeRow: View {
    let type: PassportStats.WinType
    let style: SeatStyle
    /// Every win in the slice, which the share is taken of.
    let total: Int
    /// The scale the spread is drawn on; nil where there is none.
    let scale: ClosedRange<Double>?

    var body: some View {
        HStack(spacing: 8) {
            SeatBadge(style: style)
            VStack(alignment: .leading, spacing: 8) {
                PassportTypeHeading(style: style, count: type.count, total: total)

                if let scale {
                    PassportSpread(lowest: Double(type.fewest), highest: Double(type.most),
                                   average: type.average, axis: scale, color: style.color)
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Avg. \(Text(verbatim: type.average.formatted(.number.precision(.fractionLength(1)))).fontWeight(.semibold).foregroundStyle(.primary)) times",
                         comment: "On the Passport: how many applications a win in one class of seat took on average.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // The fewest to the most, or the one count where they
                    // are one, so the corner is never empty.
                    if type.most > type.fewest {
                        Text("\(type.fewest)–\(type.most) times",
                             comment: "On the Passport: the fewest and the most applications a win in one class of seat took.")
                    } else {
                        Text("^[\(type.fewest) time](inflect: true)")
                    }
                }
                .font(.system(size: 11.5))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A class's name, how many it holds and its share of the whole, on one
/// baseline as a ranking row sets them — By Ticket Type's and Entries to
/// Win's alike.
private struct PassportTypeHeading: View {
    let style: SeatStyle
    let count: Int
    let total: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            style.label
                .font(Font(SeatBadge.nameFont))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(count.formatted())
                .font(.system(size: 13, weight: .bold))
                .monospacedDigit()
            Text((Double(count) / Double(max(1, total))).formatted(.percent.precision(.fractionLength(0))))
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
        }
    }
}

/// The two ends of a section's scale, small under its last row behind a
/// dashed rule, and set in from the badges so they stand under the spreads.
private struct PassportScaleEnds<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            content
            // The room the rows' chevrons take, so the ends stand under the
            // spreads' own.
            RowChevron().hidden()
                .padding(.leading, 6)
                .leftOutOfPassportImage()
        }
            .font(.system(size: 9.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .padding(.top, 8)
            .overlay(alignment: .top) {
                HorizontalRule()
                    .stroke(.quaternary, style: StrokeStyle(lineWidth: 0.5, dash: [3, 2]))
                    .frame(height: 0.5)
            }
            .padding(.leading, 30)
            .padding(.top, -4)
    }
}

/// A class's least to its most — the cheapest ticket to the dearest, or the
/// fewest applications a win took to the most — as a span on the section's
/// scale, and a dot at its average.
private struct PassportSpread: View {
    let lowest: Double
    let highest: Double
    let average: Double
    let axis: ClosedRange<Double>
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            // Inset by the dot's radius at both ends, so the least and the
            // most sit inside the track rather than half off it.
            let inner = max(0, proxy.size.width - 10)
            let low = fraction(lowest) * inner
            let high = fraction(highest) * inner
            let middle = proxy.size.height / 2
            Capsule()
                .fill(color.opacity(0.35))
                .frame(width: high - low, height: proxy.size.height)
                .position(x: 5 + (low + high) / 2, y: middle)
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
                .background {
                    Circle()
                        .fill(Color(.systemBackground).opacity(0.95))
                        .frame(width: 14, height: 14)
                }
                .position(x: 5 + fraction(average) * inner, y: middle)
        }
        .frame(height: 6)
        .background(Capsule().fill(.quaternary))
        .accessibilityHidden(true)
    }

    private func fraction(_ value: Double) -> CGFloat {
        CGFloat((value - axis.lowerBound) / (axis.upperBound - axis.lowerBound))
    }
}

/// One ticket: its class, the event, and what it cost.
///
/// Its own type for the reason ``PassportSpanRow`` is: the card shows two and
/// the sheet behind its See All shows the rest.
private struct PassportTicketRow: View {
    /// Which clock the day and times are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue
    let ticket: PassportStats.Ticket
    /// The currency the card adds up in.
    let currency: String
    let style: SeatStyle

    var body: some View {
        HStack(spacing: 11) {
            SeatBadge(style: style)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: ticket.event.title)
                    .font(.system(size: 14, weight: .semibold))
                    .titleLines()
                    .multilineTextAlignment(.leading)
                // A pass, counted once on its first show, says how many it was for.
                Group {
                    if ticket.shows.count > 1 {
                        Text("\(ticket.event.shown(on: timeDisplay).dayLine) · \(Text("Pass for ^[\(ticket.shows.count) show](inflect: true)"))")
                    } else {
                        Text(verbatim: "\(ticket.event.shown(on: timeDisplay).dayLine) · \(ticket.event.venue)")
                    }
                }
                .font(.system(size: 11.5))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Exactly as paid where it was paid in the card's currency; else
            // converted, with what was paid under it where that was in one.
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: isConverted || ticket.isMixed
                     ? Currencies.format(whole: ticket.price, in: currency)
                     : ticket.paid.formatted)
                    .font(.system(size: 15, weight: .bold))
                    .kerning(-0.3)
                if isConverted {
                    Text(verbatim: ticket.paid.formatted)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var isConverted: Bool { ticket.paid.currency != currency }
}

/// A list of the card's tickets: every ticket under its seat-type filter,
/// behind either See All — dearest first behind Highest Price and cheapest
/// first behind Lowest, each titled for the end it was opened from, as
/// ``PassportExtremesSheet`` is — or every ticket of one class, dearest
/// first, behind its row under By Ticket Type and titled with its name.
///
/// A drawer with the rows ruled off, as ``PassportExtremesSheet`` draws its
/// own: these are events with a figure each, not a ranking with a bar.
private struct PassportTicketSheet: View {
    /// In the order they are listed.
    let tickets: [PassportStats.Ticket]
    let title: Text
    /// The currency the card adds up in.
    let currency: String
    let styles: SeatStyles
    /// The class the card was filtered to, named in the eyebrow; nil for all.
    let seatType: Text?

    var body: some View {
        PassportEventDrawer(eyebrow: eyebrow, title: title) { open in
            PassportRuledRows(items: tickets) { open($0.event) } row: { ticket in
                PassportTicketRow(ticket: ticket, currency: currency, style: styles[ticket.seatClass])
            }
        }
    }

    private var eyebrow: Text {
        if let seatType {
            Text("^[\(tickets.count) ticket](inflect: true) · \(seatType)")
        } else {
            Text("^[\(tickets.count) ticket](inflect: true)")
        }
    }
}

/// The bar under a ranked row, drawn against the longest in its own list.
///
/// Against the list's own maximum rather than against the library, so the
/// shape of the ranking is legible whether the reader has been to four events
/// or four hundred.
struct PassportBar<Fill: ShapeStyle>: View {
    let fraction: Double
    let fill: Fill
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(fill)
                // Never nothing: a row that is in the list has a bar, however
                // far down the ranking it sits.
                .frame(width: max(4, proxy.size.width * min(1, max(0, fraction))))
        }
        .frame(height: height)
        .background(Capsule().fill(.quaternary))
        .accessibilityHidden(true)
    }
}

#Preview {
    NavigationStack {
        EventPassportView()
    }
    .library(EventStore.preview)
}

/// Performer Groups opened from Top Performers — a value of its own for
/// `sheet(item:)`, which opens on what it is handed rather than on a flag
/// read later.
struct PerformerGroupsOpening: Identifiable {
    let id = UUID()
}

/// How Top Performers counts a group and its members, as a capsule in the
/// card's header beside its Share, opening the two ways (``PerformerCounting``)
/// and Performer Groups. Before any group is kept it says nothing about
/// counting — there is nothing to count either way — and opens the way to
/// keeping one. Left out of the card drawn as a picture.
struct PerformerCountingMenu: View {
    @Binding var counting: PerformerCounting
    let hasGroups: Bool
    let openGroups: () -> Void

    var body: some View {
        Menu {
            if hasGroups {
                Picker("Count Performers", selection: $counting) {
                    ForEach(PerformerCounting.allCases) { Text($0.label).tag($0) }
                }
                Divider()
            }
            Button("Performer Groups", systemImage: "person.3", action: openGroups)
        } label: {
            HStack(spacing: 5) {
                if hasGroups {
                    Text(counting.label)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .bold))
                } else {
                    Image(systemName: "person.3")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .passportHeaderCapsule()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Count Performers"))
        .accessibilityValue(hasGroups ? Text(counting.label) : Text(verbatim: ""))
        .sensoryFeedback(.selection, trigger: counting)
        .leftOutOfPassportImage()
    }
}
