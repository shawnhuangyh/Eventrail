import SwiftUI

/// Which of the Me tab's lists has been opened in full.
enum MeList: Hashable {
    case onThisDay, tickets, favorites, following, notOnAccount
}

/// The reader's own library at a glance: what it holds, when it was last
/// imported, and what it keeps in front of them.
///
/// Everything that configures the app lives behind the gear rather than on this
/// screen. What is left is the library itself.
struct MeView: View {
    @Environment(EventStore.self) private var store
    /// Declared to be drawn again as the day turns — see ``EnvironmentValues/today``.
    @Environment(\.today) private var today
    /// And as a round turns between midnights — see ``EnvironmentValues/ticketsTurn``.
    @Environment(\.ticketsTurn) private var ticketsTurn
    @Environment(FollowedDates.self) private var followed
    @Environment(VenueRegions.self) private var venues
    @Environment(RefreshNotices.self) private var notices: RefreshNotices?
    @Environment(\.scenePhase) private var scenePhase


    @State private var openEvent: Event?
    /// The to-do whose own sheet is open, from its row on the Tickets card.
    @State private var openTodo: TicketTodoLink?
    /// The round whose own page is open, from its row on the Tickets card.
    @State private var editingRound: TicketRound?
    /// The round whose serial codes are being put in.
    @State private var fillingRound: TicketRound?
    /// And the one whose codes are next, once its own page has closed.
    @State private var fillingNext: TicketRound?
    /// What was last marked on the Tickets card, while it can be taken back.
    @State private var undo: TicketTodoUndo?
    /// How to put back a favorite just un-hearted. One pill at a time: each
    /// puts the other away.
    @State private var removal: RemovalUndo?
    /// Which clock the card's deadlines are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue
    /// How a group and its members are counted in Performers Seen — see
    /// ``PerformerCounting``.
    @AppStorage(PerformerCounting.storageKey) private var counting = PerformerCounting.groups
    @State private var isLinking = false
    @State private var isConfirmingUnlink = false
    @State private var isShowingSettings = false

    /// How much of each list the cards show before sending the rest to a
    /// screen of its own. Enough to be a summary of what is there, few enough
    /// that the two cards below the account cannot push each other off the
    /// bottom as the library grows.
    private static let cardLimit = 5

    private var library: [Event] { store.library }
    private var performers: [PerformerProfile] { store.followedProfiles }

    /// The linked handle, and how the account presents itself — only while
    /// one is linked, since an unlink leaves nothing to caption.
    private var handle: String? { store.eventernoteHandle }
    private var profile: LinkedProfile? { store.eventernoteProfile }

    /// Where the iPhone Duo's fold crosses the screen — see ``cards``.
    @State private var fold: Fold?
    /// Whether a Mac's window is wide enough for the cards to stand in two
    /// columns (``leastTwoColumnWidth``) — measured as the answer rather than
    /// the width, which redrew the tab on every point a window was dragged
    /// through, and on every turn of an iPhone or an iPad.
    @State private var isTwoColumn = false

    /// How wide a Mac's window has to be for the cards to stand in two
    /// columns: two phones' cards.
    nonisolated private static let leastTwoColumnWidth: CGFloat = 2 * Fold.leastWindowHalf

    var body: some View {
        NavigationStack {
            cards
            .readingFold(into: $fold, parting: .halves)
            .onGeometryChange(for: Bool.self) {
                isMac && $0.size.width >= Self.leastTwoColumnWidth
            } action: { isTwoColumn = $0 }
            // The tab draws the notices, save while the pill stands where it
            // would draw them.
            .refreshNotices(aboveBar: true, showing: undo != nil || removal != nil)
            .undoPill($undo)
            .undoPill($removal)
            .onChange(of: undo?.id) { if undo != nil { removal = nil } }
            .washBackground()
            .navigationTitle("Me")
            .largeTitleOnMac(Text("Me"))
            .venueDestination()
            .navigationDestination(for: PassportLink.self) { _ in EventPassportView() }
            .navigationDestination(for: PassportSongsLink.self) { PassportSongsView(link: $0) }
            .navigationDestination(for: MeList.self) { list in
                switch list {
                case .onThisDay: OnThisDayView()
                case .tickets: TicketsView()
                case .favorites: FavoriteEventsView()
                case .following: FollowedPerformersView()
                case .notOnAccount: NotOnAccountView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
                }
            }
            .eventSheet($openEvent)
            .sheet(item: $openTodo) { link in
                TicketTodoSheet(todo: link)
                    .macSheetSize(.form)
            }
            .sheet(item: $editingRound, onDismiss: goOnToCodes) { round in
                LotteryEntryView(event: round.event, tracking: store.tracking(for: round.event), entry: round.entry) {
                    fillingNext = TicketRound(event: round.event, entry: $0, cost: nil)
                }
                    .macSheetSize(.form)
            }
            .sheet(item: $fillingRound) { round in
                SerialCodesView(event: round.event, id: round.entry.id)
                    .macSheetSize(.form)
            }
            .sheet(isPresented: $isLinking) {
                EventernoteAccountSheet()
                    .macSheetSize(.form)
            }
            .sheet(isPresented: $isShowingSettings) {
                SettingsView()
                    .macSheetSize(.form)
            }
            // The same read the Following tab does, and the same object holds
            // it — whichever screen the reader opens first pays for it, and
            // only when what it holds is stale.
            .task(id: followed.loadKey(for: performers)) { await loadFollowed() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await loadFollowed() } }
            }
        }
    }

    // MARK: - The cards, around the fold

    private static let verticalPadding: CGFloat = 10
    private static let spacing: CGFloat = 14

    /// The cards in one scrolling column — or, on an open iPhone Duo,
    /// laid out around the fold, and on an iPad around its middle, whichever
    /// way it is held, as the Duo open on its side.
    ///
    /// With the fold running down the screen, the Duo open on its side, each
    /// half is a column scrolling on its own, as the Passport's pages do: the
    /// account, today's memories and the Passport in the one before it, under
    /// the title, the three lists in the one after, from the top of the
    /// screen — and so laid out last and first (``FoldSplitLayout``). One
    /// scroll view under both, as they were, carried the short column along
    /// with the long one. With the Duo turned and the fold running across:
    /// the account and the Passport full width and at their own heights, as
    /// on an iPhone, then the rest two by two, each list sampling fewer rows,
    /// one run of cards with nothing held back for the fold. Not
    /// `DuoTurnedMe.dc.html`'s two cards side by side stretched to the fold,
    /// which left both mostly empty panel, nor a gap kept over the fold,
    /// which read as a hole.
    ///
    /// The Passport stands over the tickets wherever the two share a column
    /// (Shawn).
    ///
    /// On a Mac whose window is wide enough, two columns, each scrolling on
    /// its own: the account, the Passport, the tickets and today's memories,
    /// then the two lists — on Shawn's word, where the Mac design draws
    /// three, with the Passport a column of its own.
    ///
    /// Each card worked out on its own (``Apart``), as the event sheet's are:
    /// in one body the six took seven tenths of the stack an iPhone's main
    /// thread has in a Debug build.
    @ViewBuilder
    private var cards: some View {
        // Once a drawing, over the whole library: read twice in the grid.
        let today = onThisDay
        if isTwoColumn {
            // The columns' own margins meet between them, twice a margin.
            HStack(alignment: .top, spacing: -16) {
                column {
                    Apart { accountCard }
                    Apart { passportCard }
                    Apart { ticketsCard }
                    Apart { onThisDayCard(today) }
                }
                column {
                    Apart { favoritesCard }
                    Apart { followingCard }
                }
                .standingAfterTheFold()
            }
        } else {
            foldedCards(today)
        }
    }

    @ViewBuilder
    private func foldedCards(_ today: OnThisDay) -> some View {
        switch fold {
        case let fold? where fold.axis == .vertical:
            FoldSplitLayout(fold: fold) {
                column {
                    Apart { ticketsCard }
                    Apart { favoritesCard }
                    Apart { followingCard }
                }
                .castingShadowsToTheFold()
                .standingAfterTheFold()
                column {
                    Apart { accountCard }
                    Apart { onThisDayCard(today) }
                    Apart { passportCard }
                }
                .castingShadowsToTheFold()
            }
        case .some:
            let hasMemories = !today.memories.isEmpty
            ScrollView {
                VStack(spacing: 12) {
                    Apart { accountCard }
                    Apart { passportCard }
                    Apart { ticketsCard }
                    // On a day with memories the followed performers take a
                    // row of their own rather than leave a hole beside them.
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        GridRow {
                            if hasMemories { Apart { onThisDayCard(today) } } else { Apart { favoritesCard } }
                            if hasMemories { Apart { favoritesCard } } else { Apart { followingCard } }
                        }
                        if hasMemories {
                            GridRow {
                                Apart { followingCard }.gridCellColumns(2)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, Self.verticalPadding)
            }
        case nil:
            column {
                Apart { accountCard }
                Apart { passportCard }
                Apart { ticketsCard }
                Apart { onThisDayCard(today) }
                Apart { favoritesCard }
                Apart { followingCard }
            }
        }
    }

    /// A scrolling column of cards.
    private func column(@ViewBuilder _ cards: () -> some View) -> some View {
        ScrollView {
            VStack(spacing: Self.spacing) { cards() }
                .padding(.horizontal, 16)
                .padding(.vertical, Self.verticalPadding)
        }
    }

    /// Whether the cards stand in a grid either side of a fold that runs
    /// across the screen, each as tall as the tallest beside it and sampling
    /// fewer rows.
    private var isGrid: Bool { fold?.axis == .horizontal }

    /// How tall a card's panel is drawn: as tall as its row in the grid, as
    /// tall as it needs everywhere else. Before the panel, so the panel grows
    /// with it.
    private var cardHeight: CGFloat? { isGrid ? .infinity : nil }

    // MARK: - The account, and the one thing it is for

    /// The account and the import it feeds are one card, because they are one
    /// intention: bring the library up to date from Eventernote. Refresh needs
    /// an account to refresh from, so with none linked the row that names one
    /// sits directly beneath it rather than on a screen of its own. Linked, it
    /// is changed or unlinked once in a long while, from a menu
    /// (``accountMenu``).
    ///
    /// Eventrail reads Eventernote's public pages and nothing else. There is no
    /// login behind this card, and nothing is ever written back.
    private var accountCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                AccountAvatar(url: profile?.avatarURL, width: 58)

                VStack(alignment: .leading, spacing: 5) {
                    accountTitle
                        .scalingFont(size: 16, weight: .semibold)
                        .lineLimit(1)
                    VStack(alignment: .leading, spacing: 3) {
                        if let handle = profile != nil ? handle : nil {
                            Text(verbatim: "@\(handle)")
                                .lineLimit(1)
                        }
                        accountCounts
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .scalingFont(size: 12)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    Task { await refreshLibrary() }
                } label: {
                    Text(store.isRefreshing ? "Refreshing" : "Refresh")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.brandTint)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 9)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .capsulePanel()
                .disabled(store.isRefreshing || handle == nil)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .padding(16)

            HStack(spacing: 8) {
                // Redrawn by the minute, as a page's footnote is: left open,
                // the tab went on saying "10 seconds ago".
                TimelineView(.everyMinute) { _ in
                    refreshDetail
                        .scalingFont(size: 12)
                        .foregroundStyle(store.refreshFailure == nil ? .secondary : Color.favorite)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if handle != nil { accountMenu }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)

            if let fraction = refreshFraction {
                ProgressView(value: fraction)
                    .linearProgressAsOnPad()
                    .tint(Color.trackTicket)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
            }

            if handle == nil {
                accountRow("Link Eventernote Account") { isLinking = true }
            } else if let missing = store.notOnAccount(library)?.count, missing > 0 {
                // Only while there is something on it: an account in step
                // with the library has nothing to send the reader to.
                notOnAccountRow(count: missing)
            }
        }
        // At its own height inside a taller panel: the Refresh button reaches
        // for the height it is offered, and spread the rows apart.
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxHeight: cardHeight, alignment: .top)
        .panel(cornerRadius: 28)
    }

    /// What is done with the account linked, beside when it was last read.
    private var accountMenu: some View {
        Menu {
            Button("Change Account", systemImage: "person.crop.circle") { isLinking = true }
            Button("Unlink Account", systemImage: "person.crop.circle.badge.xmark", role: .destructive) {
                isConfirmingUnlink = true
            }
        } label: {
            Image(systemName: "ellipsis")
                .scalingFont(size: 14, weight: .semibold)
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .disabled(store.isRefreshing)
        .accessibilityLabel(Text("More"))
        // A finger's width to tap, in the room its dots need.
        .padding(-14)
        // The question hangs off the menu that asks it: iOS points a
        // confirmation at whatever presented it, and one attached to the whole
        // screen arrives pointing at nothing in particular.
        .confirmationDialog("Unlink this Eventernote account?", isPresented: $isConfirmingUnlink,
                            titleVisibility: .visible) {
            Button("Unlink", role: .destructive) { store.unlinkAccount() }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("The events already imported stay in your library.")
        }
    }

    /// The account's own name when Eventernote has printed one, since that is
    /// how the reader knows themselves there; the handle alone otherwise, which
    /// is all a library linked before the app read the page has.
    private var accountTitle: Text {
        if let name = profile?.name {
            Text(verbatim: name)
        } else if let handle {
            Text(verbatim: "@\(handle)")
        } else {
            Text("Eventernote")
        }
    }

    /// What the account brought over, behind the handle when the title has
    /// given way to a display name. Both halves come from Eventernote: the
    /// history the import read, and the performers seeded from the favourites
    /// on the site. The handle is what every request is addressed to and what
    /// tells two accounts apart, so it stays on the card either way rather than
    /// only inside the sheet that changes it.
    /// What the library holds, on a line of its own under the handle.
    ///
    /// Two lines rather than one: the handle and the counts are different
    /// kinds of fact — who this is, and what they have — and run together they
    /// wrapped wherever the name happened to end, breaking mid-count against
    /// the Refresh button.
    ///
    /// "following" is not inflected: a count of them is still "following",
    /// never "followings".
    private var accountCounts: Text {
        Text("^[\(library.count) event](inflect: true) · \(performers.count) following")
    }

    /// Goes on from a round's page to its codes, where that was asked for.
    private func goOnToCodes() {
        fillingRound = fillingNext
        fillingNext = nil
    }

    /// The honest wording: the app reports when it last *succeeded*, never that
    /// the data is current.
    /// Whatever followed listings have gone stale, and nothing else.
    private func loadFollowed() async {
        if let outcome = await followed.load(for: performers) {
            notices?.report(.following(outcome), byHand: false)
        }
        // The card counts what is still ahead, and an event abroad is ahead
        // until its own hall's clock says otherwise.
        venues.learn(from: library)
        await venues.settle(followed.events(for: performers))
    }

    /// Refresh, and then say how it went — over the top of the screen, as well
    /// as on the card's own line, since the reader may have scrolled on.
    private func refreshLibrary() async {
        guard await store.refresh() else { return }
        notices?.report(.library(failure: store.refreshFailure), byHand: true)
    }

    private var refreshDetail: Text {
        // Said before anything else: with no account there is nothing to
        // refresh from, and a stale timestamp would only be confusing.
        guard handle != nil else {
            return Text("Link your account to bring your library up to date")
        }
        if store.isRefreshing {
            return workingDetail
        }
        // Counts and a short fall belong on the same line: "it worked" and "it
        // only got this far" are both true of a partial import.
        if let summary = store.importSummary, let counts = importCounts(summary) {
            guard let failure = store.refreshFailure else { return counts }
            return Text("\(counts) \(failure)")
        }
        if let failure = store.refreshFailure {
            return Text(verbatim: failure)
        }
        // The later of Refresh and the app's own read of the account
        // (``EventStore/refreshAccountIfStale()``), which moves only the
        // second: said by Refresh's alone, a library read an hour ago by
        // itself still said a fortnight.
        if let lastRead = store.accountLastRead {
            guard Date.now.timeIntervalSince(lastRead) >= 60 else { return Text("Refreshed just now") }
            return Text("Refreshed \(lastRead, format: .relative(presentation: .named))")
        }
        return Text("Never refreshed")
    }

    /// What the last import changed. The performers are counted apart from the
    /// events because they came from a different page — the account's own, and
    /// its favourites block — rather than out of the history.
    ///
    /// Either half can be the whole of it: a history that reached nothing can
    /// still have picked performers up, and usually neither number moves at all.
    private func importCounts(_ summary: EventStore.ImportSummary) -> Text? {
        var detail: Text?
        if summary.read > 0 {
            detail = Text("Imported ^[\(summary.read) event](inflect: true) — \(summary.added) added")
        }
        if summary.followed > 0 {
            let follows = Text("^[\(summary.followed) performer](inflect: true) followed from your favorites")
            detail = detail.map { Text("\($0) · \(follows)") } ?? follows
        }
        return detail
    }

    /// Which of the two passes is running. They take very different amounts of
    /// time, so saying only "Refreshing" would leave the longer one looking
    /// stuck.
    private var workingDetail: Text {
        switch store.refreshStage {
        case .readingHistory(_, 0), .none:
            Text("Reading your Eventernote history…")
        case .readingHistory(let read, let total):
            Text("Reading your history — \(read) of ^[\(total) event](inflect: true)")
        case .reimporting(let read, let total):
            Text("Re-importing — \(read) of ^[\(total) event](inflect: true)")
        }
    }

    /// How far along the running pass is. Both passes know their own length, so
    /// neither has to spin without saying how much is left.
    private var refreshFraction: Double? {
        switch store.refreshStage {
        case .readingHistory(let read, let total) where total > 0,
             .reimporting(let read, let total) where total > 0:
            Double(read) / Double(total)
        default:
            nil
        }
    }

    private func accountRow(_ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            accountRowLabel(Text(label))
        }
        .buttonStyle(.plain)
        .disabled(store.isRefreshing)
        .overlay(alignment: .top) {
            Divider().padding(.leading, 16)
        }
    }

    /// The library's events the account did not list at its last read — see
    /// ``NotOnAccountView``. Open while a refresh runs, unlike what changes
    /// the account: it only lists.
    private func notOnAccountRow(count: Int) -> some View {
        NavigationLink(value: MeList.notOnAccount) {
            accountRowLabel(Text("Not on Your Account"), count: count)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            Divider().padding(.leading, 16)
        }
    }

    private func accountRowLabel(_ label: Text, count: Int? = nil) -> some View {
        HStack(spacing: 12) {
            label
                .scalingFont(size: 14, weight: .medium)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let count {
                Text(count, format: .number)
                    .scalingFont(size: 13)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            RowChevron()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .contentShape(.rect)
    }

    // MARK: - On this day

    /// What the reader went to around today's date in earlier years (``OnThisDay``)
    /// — the most recent drawn large, the rest a line each — and the way into
    /// all of them (``OnThisDayView``).
    ///
    /// Left out on a day with nothing to show, as many are, rather than
    /// standing there empty: the other cards' empty notes say how to fill them,
    /// and there is nothing the reader could do to fill this one today.
    @ViewBuilder
    private func onThisDayCard(_ today: OnThisDay) -> some View {
        if !today.memories.isEmpty {
            OnThisDayCard(onThisDay: today, limit: isGrid ? 2 : Self.cardLimit, height: cardHeight)
        }
    }

    private var onThisDay: OnThisDay {
        OnThisDay(events: library) { store.tracking(for: $0) }
    }

    // MARK: - The Passport

    /// The way into the reader's own record of where they have been, over the
    /// three counts that summarise it.
    ///
    /// One card, built the way the two cards under it are: a ``CardHeader``
    /// with the way into the rest on its right, and the contents laid directly
    /// on the panel beneath it. The whole card is the way in, so the counts
    /// push as readily as the See All does.
    ///
    /// The three are the Passport's own numbers rather than the library's:
    /// every one is counted over the events already been to — a ticket held
    /// and the date passed — so a date still ahead moves nothing here until it
    /// has passed, and the card says what the screen behind it says.
    private var passportCard: some View {
        NavigationLink(value: PassportLink.passport) {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader(title: "Event Passport") { SeeAllLabel() }

                HStack(spacing: 0) {
                    let attended = library.filter(store.hasAttended)
                    passportTile(attended.count, tint: .trackInterest,
                                 label: "Events attended", isFirst: true)
                    // Halls only, as the Passport counts them: a stream or an
                    // undisclosed room adds none — see ``Event/isAtHall``.
                    passportTile(Set(attended.filter(\.isAtHall).map(\.venue)).count, tint: .trackTicket,
                                 label: "Venues visited", isFirst: false)
                    // A group and its members once, as the Passport counts
                    // them — see ``PerformerCounting``.
                    let groups = store.performerGroups
                    passportTile(Set(attended.flatMap { groups.names(on: $0, counting: counting) }).count,
                                 tint: .trackAttended, label: "Performers seen", isFirst: false)
                }
            }
            .padding(16)
            .frame(maxHeight: cardHeight, alignment: .top)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .panel(cornerRadius: 28)
    }

    /// One of the three counts, drawn on the card rather than in a
    /// ``StatTile`` of its own.
    ///
    /// The tints are the ones this screen has always given these three numbers;
    /// the panel is gone, because these sit *inside* one now and a panel set
    /// in a panel reads as a box of boxes. What separates them instead is a hairline, the
    /// same one the Passport's own Time at Events strip uses — three counts
    /// standing loose in a row read as three things that happen to be near each
    /// other rather than as one reading of a library.
    ///
    /// The dot leads the value on its own line rather than floating above it:
    /// a mark with a number beside it is a key, and a mark with a gap under it
    /// is a stray.
    private func passportTile(
        _ value: Int, tint: Color, label: LocalizedStringKey, isFirst: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(tint)
                    .frame(width: 8, height: 8)
                Text(value.formatted())
                    .font(.system(size: 22, weight: .bold))
                    .monospacedDigit()
            }
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, isFirst ? 0 : 14)
        .overlay(alignment: .leading) {
            // A drawn hairline rather than a `Divider`: a divider left to work
            // out its own orientation inside an overlay takes the height of
            // the tallest line instead of the cell, and stops short above the
            // caption.
            if !isFirst {
                Rectangle()
                    .fill(.separator)
                    .frame(width: 0.5)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Tickets

    /// How many rounds the card shows, as the design draws it: the next to
    /// deal with, the rest a line under them.
    private static let ticketLimit = 3

    /// Every round in progress — a lottery waiting on its result, a win to pay
    /// for or pick up — the ones that need the reader first, then the soonest,
    /// each with the button for its next step: Record for a result, Mark Paid
    /// or Mark Issued for a step, either taken back from the pill it leaves
    /// (``View/undoPill(_:)``). The way into the whole list (``TicketsView``),
    /// which holds the done ones too, as `Me.dc.html` on the Tickets page draws
    /// it.
    ///
    /// Always there, even with nothing in progress: what the card is for is
    /// said where its rows would be. See All stands wherever there is a round
    /// at all, those of events that are over included: those are the
    /// screen's to look back on, at the end of Done.
    private var ticketsCard: some View {
        // Of the events ahead alone: a round in progress is one of theirs, and
        // the rest of the library is looked through only for whether there is
        // anything to see all of.
        let list = TicketRoundList(events: store.upcoming) { store.tracking(for: $0) }
        let open = list.inProgress
        let shown = Array(open.prefix(isGrid ? 2 : Self.ticketLimit))
        return VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: TicketsView.title, count: open.isEmpty ? nil : open.count,
                       caption: ticketsCaption(list)) {
                if !list.rounds.isEmpty || library.contains(where: {
                    store.tracking(for: $0).draws.contains(where: TicketRoundList.isTriedFor)
                }) {
                    seeAll(.tickets)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, open.isEmpty ? 6 : 12)

            if open.isEmpty {
                EmptyNote(TicketCardRow.emptyNote)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, round in
                        TicketCardRow(round: round, clock: timeDisplay, showsDivider: index > 0) {
                            if let todo = round.todo {
                                openTodo = TicketTodoLink(todo)
                            } else {
                                editingRound = round
                            }
                        } fill: {
                            fillingRound = round
                        } mark: {
                            if let todo = round.todo {
                                withAnimation(.snappy) { undo = store.advance(todo) ?? undo }
                            }
                        } given: { given in
                            undo = given ?? undo
                        }
                    }
                    // The ones the card has no room for, by the next of them.
                    if open.count > shown.count {
                        let next = open[shown.count]
                        NavigationLink(value: MeList.tickets) {
                            Group {
                                if let line = next.next {
                                    Text("\(open.count - shown.count) more · \(TicketRoundText.line(line, of: next, on: timeDisplay))")
                                } else {
                                    Text("\(open.count - shown.count) more")
                                }
                            }
                            .scalingFont(size: 13, weight: .medium)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 70)
                            .padding(.trailing, 16)
                            .padding(.vertical, 11)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .top) { Divider().padding(.leading, 70) }
                    }
                }
                .padding(.bottom, 6)
            }
        }
        .frame(maxHeight: cardHeight, alignment: .top)
        .panel()
    }

    /// What needs the reader now, in red under the title: results out to be
    /// written down, and payments due within three days.
    private func ticketsCaption(_ list: TicketRoundList) -> Text? {
        var parts: [Text] = []
        if list.resultsOut > 0 {
            parts.append(Text("^[\(list.resultsOut) result](inflect: true) to record"))
        }
        if list.paymentsDueSoon > 0 {
            parts.append(Text("^[\(list.paymentsDueSoon) payment](inflect: true) due soon"))
        }
        guard var caption = parts.first else { return nil }
        for part in parts.dropFirst() { caption = Text("\(caption) · \(part)") }
        return caption.fontWeight(.semibold).foregroundStyle(.red)
    }

    // MARK: - Favorites

    /// Events hearted from the detail sheet. Favoriting is separate from what
    /// the reader records about a ticket: it says "keep this in front of me",
    /// not "I have a ticket".
    private var favoritesCard: some View {
        // Once a drawing: each ask puts them all in order again.
        let favorites = store.favorites.upcomingFirst()
        return VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: "Favorite Events",
                       count: favorites.isEmpty ? nil : favorites.count) {
                if !favorites.isEmpty {
                    seeAll(.favorites)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, favorites.isEmpty ? 6 : 12)

            if favorites.isEmpty {
                EmptyNote(FavoriteEventRow.emptyNote)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            } else {
                VStack(spacing: 0) {
                    let shown = Array(favorites.prefix(isGrid ? 2 : Self.cardLimit))
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, event in
                        FavoriteEventRow(event: event, showsDivider: index > 0, removed: { (undo, removal) = (nil, $0) }) {
                            openEvent = event
                        }
                    }
                }
                .padding(.bottom, 6)
            }
        }
        .frame(maxHeight: cardHeight, alignment: .top)
        .panel()
    }

    // MARK: - Followed performers

    /// Who the reader follows, and how much each of them has coming.
    ///
    /// The list is theirs, kept beside their library — it is not the favourite
    /// list their Eventernote account holds, which this app only ever reads.
    /// Unfollowing is here rather than only on a performer's own page, because
    /// this is the one screen that shows the list as a list.
    private var followingCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardHeader(title: "Following Performers",
                       count: performers.isEmpty
                           ? nil : performers.count) {
                if !performers.isEmpty {
                    seeAll(.following)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, performers.isEmpty ? 6 : 12)

            if performers.isEmpty {
                EmptyNote(FollowedPerformerRow.emptyNote)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            } else {
                VStack(spacing: 0) {
                    let shown = Array(performers.prefix(isGrid ? 3 : Self.cardLimit))
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, performer in
                        FollowedPerformerRow(performer: performer, showsDivider: index > 0)
                    }
                }
                .padding(.bottom, 6)
            }
        }
        .frame(maxHeight: cardHeight, alignment: .top)
        .panel()
    }

    /// The way into the whole of a list the card only samples. It stands there
    /// whenever the list has anything in it, short one included: the full
    /// screen is where a list is worked on — reordered, opened, unfollowed —
    /// and that has to be reachable without waiting for a sixth row to arrive.
    private func seeAll(_ list: MeList) -> some View {
        NavigationLink(value: list) { SeeAllLabel() }
            .buttonStyle(.plain)
    }
}

#Preview {
    MeView()
        .library(EventStore.preview)
        .environment(FollowedDates.preview)
        .environment(VenueRegions.preview)
}
