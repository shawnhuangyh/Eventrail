import CoreSpotlight
import SwiftUI
#if canImport(Playgrounds)
import Playgrounds
#endif

enum AppTab: Hashable {
    case events, following, search, me
}

/// The home tabs: what the reader has decided about, what is coming for the
/// people they follow, and themselves. On iOS 26 the tab bar is Liquid Glass
/// over the wash, and search stands beside it in the system's own detached
/// search treatment rather than taking a place in the row.
struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase

    private let store = Launch.shared.store
    /// Read from Eventernote rather than from the library, and shared by the
    /// two screens that show it — the Following tab and the Me card — so a
    /// followed performer's listing is asked for once per launch.
    private let followed = Launch.shared.followed
    /// Where each hall is, read from Eventernote's own venue pages and kept for
    /// the life of the launch beside the dates it places.
    private let venues = Launch.shared.venues
    /// What the last refresh said, wherever it was started from — see
    /// ``RefreshNotices``.
    @State private var notices = RefreshNotices()
    @State private var selection: AppTab = .events
    /// A backup the reader opened in Files and sent here. Received at the root
    /// rather than in Settings: the app can be opened from a file while any tab
    /// is showing, and from a cold launch with no Settings sheet at all.
    @State private var openedBackup: URL?
    /// An event opened from outside the app — its Live Activity, tapped, or
    /// another device's sheet, handed off — or a lottery round, from its
    /// results-day reminder (``LotteryReminders``), or Settings, from the menu
    /// bar (``AppCommands``): opened over whatever sheet is up — see
    /// ``OutsideOpens``.
    @State private var opens = OutsideOpens()
    /// The event in the frontmost sheet, offered to the reader's other
    /// devices — see ``EventHandoff``.
    @State private var handoff = EventHandoff()
    @Environment(\.openURL) private var openURL
    private let reminders = LotteryReminders.shared
    /// The reminder that an event's Live Activity can start — see
    /// ``ActivityReminders``.
    private let activityReminders = ActivityReminders.shared
    /// The times the reader wrote down for an event — see ``EventReminders``.
    private let eventReminders = EventReminders.shared
    /// The dates new on Following, said from a background read — see
    /// ``NewDateAlerts``.
    private let newDateAlerts = NewDateAlerts.shared
    /// A kept event a read found moved — see ``ChangeAlerts``.
    private let changeAlerts = ChangeAlerts.shared
    /// A day the reader went to something in an earlier year — see
    /// ``OnThisDayReminders``.
    private let onThisDayReminders = OnThisDayReminders.shared
    /// What Siri, Shortcuts or a Spotlight result asked for through an
    /// intent — see ``IntentOpens``.
    private let intentOpens = IntentOpens.shared
    /// A term handed to the Search tab from outside the app — Spotlight's
    /// Search in App, or Siri — which the tab types in and searches for.
    @State private var searchRequest: String?
    /// Whether this launch still owes the reader the welcome.
    ///
    /// Seeded once from the per-device flag ``WelcomeView`` writes for itself
    /// when the reader reaches the end of it. Deliberately not an `@AppStorage`
    /// binding the cover writes through: SwiftUI clears a presentation binding
    /// when the cover goes away for any reason, including the app being torn
    /// down around it, which would record a welcome the reader never answered.
    /// Closing it early costs them this launch's showing; it does not spend
    /// the only one they get.
    @State private var isWelcoming = !UserDefaults.standard.bool(forKey: WelcomeView.seenKey)
    /// Read only to send the watch and the widgets their copies again when it
    /// changes — see ``WatchLink`` and ``WidgetLink`` — and to print a Live
    /// Activity on the new clock.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue
    /// Whether this window has been in the background since it was last
    /// active — when it always catches up (``catchUp()``). Read off the phase
    /// it went through rather than the one it comes back from: a scene coming
    /// back from the background passes through inactive, so the phase before
    /// active is never the background.
    @State private var wasInBackground = false
    /// The day it is, moved on as it turns — see ``EnvironmentValues/today``.
    @State private var today = EnvironmentValues.startOfToday
    /// The last moment a round turned between midnights, moved on as each
    /// comes — see ``EnvironmentValues/ticketsTurn``.
    @State private var ticketsTurn = Date.now

    var body: some View {
        followingTheLibrary(root)
        // Edits are written after a short pause; leaving the app cuts that
        // short, so the last one is flushed here rather than lost. Coming back
        // is the moment to pick up whatever another device wrote meanwhile.
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                // A reminder tapped, or an intent run, while this window was
                // on its way in.
                openReminder()
                openActivityReminder()
                openEventReminder()
                openNewDates()
                openChangeAlert()
                openOnThisDay()
                takeIntentOpen()
                if wasInBackground || Self.owesCatchUp { catchUp() }
                wasInBackground = false
            case .background:
                wasInBackground = true
                store.saveNow()
                // From the listings as they stand now, which a read in the
                // foreground may have made fresh.
                newDateAlerts.scheduleRefresh()
            default:
                store.saveNow()
            }
        }
    }

    /// The tabs with the environment every screen reads, and what reaches
    /// them from outside — split from ``body`` for the compiler's sake, as
    /// ``tabs`` is.
    private var root: some View {
        tabs
        // Inside the environment lines below, for the store; over the tabs,
        // which stand a sheet deeper for it.
        .opensFromOutside()
        .hidesWindowTitleOnMac()
        // Not while the first launch's welcome is up: nothing can be opened
        // over it, and Settings asked for meanwhile opened by itself the
        // moment the reader finished it.
        .focusedSceneValue(\.appTab, isWelcoming ? nil : $selection)
        .focusedSceneValue(\.outsideOpens, isWelcoming ? nil : opens)
        // Asked about first: tapping a file is not by itself a request to fold
        // its contents into the library.
        //
        // Above the two `.environment` lines on purpose. A modifier written
        // after them wraps around them, which puts it outside the environment
        // they set — and this one reads the store out of it.
        .restoringBackup($openedBackup, asking: true)
        // Above the `.environment` lines for the same reason, and over
        // everything: the first launch has no tab worth showing yet.
        .fullScreenCover(isPresented: $isWelcoming) {
            WelcomeView()
                .rootEnvironment(rootEnvironment)
        }
        // Midnight, or the clock changed — told once the app is back if it
        // was away as it happened.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            today = EnvironmentValues.startOfToday
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            store.comesForward()
        }
        .environment(\.today, today)
        // A round turning between midnights — its results out at the time
        // written, or a payment coming under 72 hours — which the Me tab's
        // badge and the Tickets card count. Asked again as each comes, and
        // as the library moves the next one.
        .task(id: nextTicketsTurn) {
            guard let next = nextTicketsTurn else { return }
            // A second past it, so the moment itself is behind the count.
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow) + 1))
            guard !Task.isCancelled else { return }
            ticketsTurn = .now
        }
        .environment(\.ticketsTurn, ticketsTurn)
        // The store and the rest, the app's tint and its text sizes.
        .rootEnvironment(rootEnvironment)
        // A cold launch is a change of scene phase to nobody: `onChange` only
        // hears the ones after the first. Without this the calendar would only
        // ever catch up after an edit or a trip to the background, so a library
        // imported on another device could sit unmirrored indefinitely.
        .task { await store.mirrorCalendar() }
        // What the reader marked on Eventernote since the account was last
        // read, where that was long enough ago — and again on every return
        // (``catchUp()``).
        .task { await readAccountIfStale() }
        // And as iCloud answers: a device that syncs waits to hear from it
        // once before reading the account by itself, and at launch the
        // account has yet to be checked.
        .onChange(of: store.syncStatus) { Task { await readAccountIfStale() } }
        .onChange(of: store.lastFetched) { Task { await readAccountIfStale() } }
    }

    /// The copies the library is kept in step with outside the app — the
    /// Live Activities, the watch, the widgets, Spotlight and the reminders —
    /// around everything else, as they were written after it.
    private func followingTheLibrary(_ content: some View) -> some View {
        content
        // Live Activities can have fallen behind their events while the app
        // was not running — see ``EventActivities``.
        .task { await EventActivities.shared.refresh(from: store) }
        // The copies and the reminders follow every write from here on, as
        // they do the clock they are printed on; a result given from a widget
        // is written down first.
        .task {
            WidgetLink.shared.takeAnswers(into: store)
            keepInStep()
            newDateAlerts.scheduleRefresh()
        }
        // Spotlight's copy follows the writes that can move what it holds —
        // public facts only, so not a note or a read — and the Following
        // dates by itself. See ``SpotlightIndex``.
        .task { SpotlightIndex.shared.update(from: store, followed: followed) }
        .onChange(of: store.factsRevision) { SpotlightIndex.shared.update(from: store, followed: followed) }
        .onChange(of: store.revision) {
            keepInStep()
            EventActivities.shared.refreshSoon(from: store)
        }
        // An activity started from the sheet takes its reminder back, and
        // Live Activities turned off take them all.
        .onChange(of: EventActivities.shared.statuses) { activityReminders.schedule(from: store) }
        .onChange(of: EventActivities.shared.isEnabled) { activityReminders.schedule(from: store) }
        .onChange(of: timeDisplay) {
            keepInStep()
            SpotlightIndex.shared.update(from: store, followed: followed)
            EventActivities.shared.refreshSoon(from: store)
        }
    }

    /// Everything kept in step with the library a second after it last moved:
    /// the copies the watch and the widgets draw, what is scheduled — each
    /// results day still waiting a reminder that evening, one answered on
    /// another device taken back, each printed on Settings' clock — and the
    /// alerts a date read takes out of Notification Center.
    private func keepInStep() {
        WatchLink.shared.send(from: store)
        WidgetLink.shared.send(from: store)
        reminders.schedule(from: store)
        activityReminders.schedule(from: store)
        eventReminders.schedule(from: store)
        newDateAlerts.tidy(from: store, followed: followed)
        changeAlerts.tidy(from: store)
        onThisDayReminders.schedule(from: store)
    }

    /// The four tabs, and what opens over them from outside the app — split
    /// from ``body``, whose one chain of modifiers ran past what the compiler
    /// would type-check.
    private var tabs: some View {
        TabView(selection: $selection) {
            Tab("My Events", systemImage: "calendar", value: AppTab.events) {
                EventsTab()
            }

            Tab("Following", systemImage: "person.2", value: AppTab.following) {
                FollowingTab()
            }
            .badge(unreadFollowing)

            Tab("Me", systemImage: "person.crop.circle", value: AppTab.me) {
                MeTab()
            }
            .badge(urgentTodos)

            Tab(value: AppTab.search, role: .search) {
                SearchTab(request: $searchRequest)
            }
        }
        // Selecting the search tab opens the field straight away, rather than
        // waiting for a second tap. visionOS has no equivalent.
        #if !os(visionOS)
        .tabViewSearchActivation(.searchTabSelection)
        #endif
        .onOpenURL { url in
            if let id = Self.eventID(in: url) {
                guard let event = store.event(id: id) else { return }
                // A widget's link to one round of the event's — see
                // ``RoundLink`` — opens the round's own page, where its
                // result is written down; one gone since opens the event.
                if let round = RoundLink.entry(in: url),
                   let entry = store.tracking(for: event).lotteries.first(where: { $0.id == round }) {
                    opens.open(.round(LotteryRow(event: event, entry: entry)))
                } else {
                    opens.open(.event(event))
                }
            } else if url.isFileURL {
                // Only a file is a backup: any other link reaching the app was
                // asked "Restore this backup?" about, and failed reading it.
                openedBackup = url
            }
        }
        // Offered while an event's sheet is up, and taken back as it closes.
        .userActivity(EventHandoff.activityType, element: handoff.shown) { event, activity in
            EventHandoff.fill(activity, with: event)
        }
        .onContinueUserActivity(EventHandoff.activityType) { activity in
            continueHandoff(activity)
        }
        // A result tapped in Spotlight — see ``SpotlightIndex``.
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                  let request = SpotlightIndex.opening(identifier, in: store) else { return }
            open(request)
        }
        // Search in App, under Spotlight's results: Eventernote's own search,
        // with what was typed there.
        .onContinueUserActivity(CSQueryContinuationActionType) { activity in
            guard let term = activity.userInfo?[CSSearchQueryString] as? String else { return }
            search(for: term)
        }
        .onChange(of: intentOpens.waiting, initial: true) { takeIntentOpen() }
        // The ticket sheet on the round's own page, where its result is
        // written down — or the event, where the round has gone since.
        .onChange(of: reminders.opened, initial: true) { openReminder() }
        // The event, and its Live Activity started.
        .onChange(of: activityReminders.opened, initial: true) { openActivityReminder() }
        // The event, where its queue tickets are.
        .onChange(of: eventReminders.opened, initial: true) { openEventReminder() }
        // The new date, or Following for several.
        .onChange(of: newDateAlerts.opened, initial: true) { openNewDates() }
        // The event that moved, on what it was and what it is now.
        .onChange(of: changeAlerts.opened, initial: true) { openChangeAlert() }
        // What the reader went to on this day.
        .onChange(of: onThisDayReminders.isOpened, initial: true) { openOnThisDay() }
    }

    /// When the app last caught up on coming back (``catchUp()``) — once for
    /// the process, whose store every window shares.
    private static var caughtUp: Date?

    /// How long a window that only lost the focus is back before the app
    /// catches up again.
    private static let catchUpPatience: TimeInterval = 5 * 60

    /// Whether coming back from a window that only lost the focus is owed a
    /// catch-up. From the background it always is. A window only loses the
    /// focus on a Mac at every switch to another app or to another of its
    /// windows, and on an iPhone at a glance at Notification Center — and
    /// each was a pass over the whole calendar and Spotlight's copy.
    private static var owesCatchUp: Bool {
        caughtUp.map { Date.now.timeIntervalSince($0) >= catchUpPatience } ?? true
    }

    /// What coming back to the app catches up on.
    private func catchUp() {
        Self.caughtUp = .now
        // In this order: the account waits on iCloud from when the app came
        // back, which the first says.
        Task {
            await store.syncNow()
            await readAccountIfStale()
        }
        Task { await EventActivities.shared.refresh(from: store) }
        // A Won or Lost tapped on the Lotteries widget while away.
        WidgetLink.shared.takeAnswers(into: store)
        // An event whose day ended while the app was away leaves the watch's
        // list too, notifications may have been turned on or off in Settings,
        // and dates read on another device.
        keepInStep()
        // The flyers cached since the last pass, which no write marks.
        SpotlightIndex.shared.update(from: store, followed: followed)
    }

    /// Reads the linked account's lists again where they have gone stale —
    /// see ``EventStore/refreshAccountIfStale()``. The app's own doing, so
    /// only a failure is said, as the Welcome screen's first import says only
    /// one.
    private func readAccountIfStale() async {
        guard await store.refreshAccountIfStale() else { return }
        notices.report(.library(failure: store.refreshFailure), byHand: false)
    }

    /// What every screen is handed through the environment, and every sheet
    /// presented from here again — see ``RootEnvironment``.
    private var rootEnvironment: RootEnvironment {
        RootEnvironment(store: store, followed: followed, venues: venues,
                        notices: notices, opens: opens, handoff: handoff)
    }

    /// How many Following dates the reader has not looked at — the count the
    /// tab's own subtitle gives, carried on its item in the tab bar too, so
    /// it is seen from every tab. None leaves the item without a badge.
    private var unreadFollowing: Int {
        followed.unread(for: store.followedProfiles, in: store).count
    }

    /// How many payments for tickets won are close (``TicketTodo/isUrgent(at:)``):
    /// what the Me tab's Tickets card says in red beside the results out,
    /// carried on the tab's item so it is seen from every tab. None leaves the
    /// item without a badge.
    private var urgentTodos: Int {
        TicketTodoList(events: store.upcoming) { store.tracking(for: $0) }.urgent().count
    }

    /// When a round next turns between midnights, which ``ticketsTurn`` is
    /// moved on at — see ``TicketRoundList/nextTurn(in:after:tracking:)``.
    private var nextTicketsTurn: Date? {
        TicketRoundList.nextTurn(in: store.upcoming) { store.tracking(for: $0) }
    }

    /// Opens the round a results-day reminder was tapped for, in this window
    /// — only while it is the one in front. On an iPad each window has a root
    /// of its own and the reminder is one for the app, so whichever window's
    /// root heard it first used to take it, the one in the other half of the
    /// screen or behind as often as not. A tap brings forward the window it
    /// was meant for, and that window opens it as it comes in.
    private func openReminder() {
        guard scenePhase == .active, let opened = reminders.opened else { return }
        reminders.opened = nil
        guard let event = store.event(id: opened.eventID) else { return }
        if let entry = store.tracking(for: event).lotteries.first(where: { $0.id == opened.entryID }) {
            opens.open(.round(LotteryRow(event: event, entry: entry)))
        } else {
            opens.open(.event(event))
        }
    }

    /// Opens the event a Live Activity reminder was tapped for and starts its
    /// activity — in this window, only while it is the one in front, for the
    /// reason a results-day reminder waits for it (``openReminder()``). Where
    /// the activity cannot start after all — its times moved since — the
    /// sheet's own button stands there to try, and says from when.
    private func openActivityReminder() {
        guard scenePhase == .active, let id = activityReminders.opened else { return }
        activityReminders.opened = nil
        guard let event = store.event(id: id) else { return }
        opens.open(.event(event))
        let tracking = store.tracking(for: event)
        Task { try? await EventActivities.shared.start(for: event, tracking: tracking) }
    }

    /// Opens the event a reminder of its own was tapped for — in this window,
    /// only while it is the one in front, for the reason a results-day
    /// reminder waits for it (``openReminder()``).
    private func openEventReminder() {
        guard scenePhase == .active, let id = eventReminders.opened else { return }
        eventReminders.opened = nil
        if let event = store.event(id: id) { opens.open(.event(event)) }
    }

    /// Opens what a new-date alert was tapped for: its one date — read, as a
    /// row opened on Following is — or the Following tab, under any sheet,
    /// for several or for a date gone since. In this window, only while it
    /// is the one in front, for the reason a results-day reminder waits for
    /// it (``openReminder()``).
    private func openNewDates() {
        guard scenePhase == .active, let ids = newDateAlerts.opened else { return }
        newDateAlerts.opened = nil
        if ids.count == 1, let date = followed.event(id: ids[0]) {
            store.markRead([date], read: true)
            opens.open(.event(date))
        } else if ids.count == 1, let event = store.event(id: ids[0]) {
            opens.open(.event(event))
        } else {
            selection = .following
        }
    }

    /// Opens the event a change alert was tapped for, read, its sheet leading
    /// with what moved — what it was and what it is now
    /// (``EventStore/markRead(_:changedFrom:)``). In this window, only while
    /// it is the one in front, for the reason a results-day reminder waits
    /// for it (``openReminder()``).
    private func openChangeAlert() {
        guard scenePhase == .active, let opened = changeAlerts.opened else { return }
        changeAlerts.opened = nil
        guard let event = store.event(id: opened.eventID) else { return }
        if event.isUpcoming { store.markRead(event, changedFrom: opened.before) }
        opens.open(.event(event))
    }

    /// Opens On This Day, as its reminder was tapped — in this window, only
    /// while it is the one in front, for the reason a results-day reminder
    /// waits for it (``openReminder()``).
    private func openOnThisDay() {
        guard scenePhase == .active, onThisDayReminders.isOpened else { return }
        onThisDayReminders.isOpened = false
        opens.open(.onThisDay)
    }

    /// Opens what an intent asked for, in this window — only while it is the
    /// one in front, for the reason a reminder waits for it (``openReminder()``).
    private func takeIntentOpen() {
        guard scenePhase == .active, let request = intentOpens.waiting else { return }
        intentOpens.waiting = nil
        open(request)
    }

    /// Opens what Spotlight, Siri or Shortcuts asked for, over whatever is up.
    /// An event this device no longer holds — removed, or a Following date
    /// gone from the listing — opens its page in the browser, as a handed-off
    /// event this device cannot read does.
    private func open(_ request: IntentOpen) {
        switch request {
        case .event(let id):
            if let event = store.event(id: id) ?? followed.event(id: id) {
                opens.open(.event(event))
            } else {
                openURL(EventernoteClient.site.appending(path: "events/\(id)"))
            }
        case .performer(let profile):
            opens.open(.performer(.profile(profile)))
        case .venue(let link):
            opens.open(.venue(link))
        case .search(let term):
            search(for: term)
        }
    }

    /// The Search tab, searching Eventernote for `term`. Under a sheet, if one
    /// is up: it is the reader's to put away.
    private func search(for term: String) {
        selection = .search
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        if !term.isEmpty { searchRequest = term }
    }

    /// Opens the event another device offered through Handoff: the copy it
    /// sent, which the sheet answers with this device's own where it holds
    /// one. A copy this build cannot read falls back to whatever this device
    /// holds under the page's address, and with nothing held, the page itself
    /// opens in the browser — where Handoff would have taken a device without
    /// the app.
    private func continueHandoff(_ activity: NSUserActivity) {
        if let event = EventHandoff.event(in: activity)
            ?? activity.webpageURL.flatMap(Self.eventID(in:)).flatMap(store.event(id:)) {
            opens.open(.event(event))
        } else if let page = activity.webpageURL {
            openURL(page)
        }
    }

    /// The event a link to its Eventernote page names — what a Live Activity
    /// and a widget open the app with, and the page a handed-off event points
    /// at.
    private static func eventID(in url: URL) -> Event.ID? {
        guard url.host() == "www.eventernote.com" else { return nil }
        let path = url.pathComponents
        guard path.count == 3, path[1] == "events", !path[2].isEmpty else { return nil }
        return path[2]
    }
}

// The four tabs' screens, each made by a view of its own with nothing in it to
// differ. The root is drawn again at every write to the library, for the badges
// and for what follows it outside the app, and a screen made in its body was
// handed over as a new one each time — its queries of `UserDefaults` are —
// and drawn again with it, whatever tab was in front. Each is drawn again only
// as something it reads itself moves.

private struct EventsTab: View {
    var body: some View { EventsView().refreshNotices() }
}

private struct FollowingTab: View {
    var body: some View { FollowingView().refreshNotices() }
}

private struct MeTab: View {
    var body: some View { MeView().refreshNotices() }
}

private struct SearchTab: View {
    @Binding var request: String?

    var body: some View { SearchView(request: $request).refreshNotices() }
}

#Preview {
    RootView()
}

/// What the app keeps for the life of the process: the library, the followed
/// performers' dates and where their halls are.
///
/// Made once, here, and never in a view's initializer. SwiftUI makes a view
/// value as often as it likes and keeps only the first `@State` it was given;
/// every other `EventStore` a `RootView()` made still opened the library —
/// with iCloud Sync on, a second CloudKit mirror of the same file, which Core
/// Data refuses and goes on retrying. That kept the app busy for as long as
/// syncing was on.
@MainActor
final class Launch {
    static let shared = Launch()

    let store: EventStore
    let followed: FollowedDates
    let venues: VenueRegions

    /// Made together, so the dates know which clock each hall keeps before
    /// any screen reads them — see ``FollowedDates/hallZone``. Four answers,
    /// none of them asked for here: a hall ``VenueRegions`` places in one of
    /// the site's areas is in Japan; the library's own copy of the event
    /// carries its hall's clock once a placing retimed it; a hall abroad
    /// whose clock ``VenueRegions/settleClocks(for:)`` settled from its
    /// address keeps that; and a hall placed under any address — the reader
    /// opening the event places it — answers by its name.
    private init() {
        let kept = FollowedDates.startReading()
        let store = EventStore()
        let followed = FollowedDates(kept: kept)
        let venues = VenueRegions()
        followed.hallZone = { event in
            if venues.region(of: event) != nil { return Event.publishedZone }
            if let kept = store.keptTimeZone(of: event.id), kept != Event.publishedZone {
                return kept
            }
            if let zone = venues.timeZone(of: event) { return zone }
            return VenuePlaces.shared.timeZone(ofHallNamed: event.venue)
        }
        // Each of the three only ever counts up, so their sum moves with any.
        followed.clocksRevision = {
            store.clocksRevision + venues.clocksRevision + VenuePlaces.shared.clocksRevision
        }
        // A kept event a read found moved is said — see ``ChangeAlerts``.
        store.onMoved = { [weak store] move in
            guard let store else { return }
            ChangeAlerts.shared.noticed(move, in: store)
        }
        self.store = store
        self.followed = followed
        self.venues = venues
    }
}

/// What the root hands every screen through the environment: the library and
/// its rows, the dates and the halls read from Eventernote, and the objects
/// the root keeps for refresh notices, opens from outside and Handoff.
///
/// One value, so a sheet presented from the root can be handed it again
/// (``SwiftUI/View/rootEnvironment(_:)``). **On a Mac a sheet presented from
/// the root of a window takes its environment from the window rather than
/// from the view it is attached to**, so it opened without any of this: the
/// Settings sheet opened from the menu bar crashed reading the store, and so
/// would the Welcome screen and anything opened from outside the app. Handed
/// again on every platform, where it changes nothing.
struct RootEnvironment: Equatable {
    let store: EventStore
    let followed: FollowedDates
    let venues: VenueRegions
    let notices: RefreshNotices
    let opens: OutsideOpens
    let handoff: EventHandoff

    static func == (lhs: RootEnvironment, rhs: RootEnvironment) -> Bool {
        lhs.store === rhs.store && lhs.followed === rhs.followed && lhs.venues === rhs.venues
            && lhs.notices === rhs.notices && lhs.opens === rhs.opens && lhs.handoff === rhs.handoff
    }
}

extension EnvironmentValues {
    /// The root's environment, for a presenter to hand the sheet it presents
    /// — see ``RootEnvironment``. Nil only in a preview.
    @Entry var rootEnvironment: RootEnvironment?

    /// The start of the day it is, moved on by the root at midnight and at a
    /// change of clock.
    ///
    /// What a screen counting from today declares, whether or not it reads
    /// it: those screens count from `.now` as they draw, and nothing else
    /// draws them again as the day turns — a tab left open overnight, as a
    /// Mac's window is, kept yesterday's memories on the Me tab and
    /// yesterday's "1 day" on every row of My Events.
    @Entry var today = startOfToday

    static var startOfToday: Date { Calendar.gregorian().startOfDay(for: .now) }

    /// The last moment a round of the library turned by the clock alone,
    /// between midnights — its results out at the time written beside its
    /// day, or a payment coming under 72 hours
    /// (``TicketRoundList/nextTurn(in:after:tracking:)``) — moved on by the
    /// root as each comes.
    ///
    /// Declared, as ``today`` is, by what counts them from `.now` as it
    /// draws: the Tickets card on Me, its caption in red, and the Tickets
    /// screen's Needs You, which kept a payment out of red until midnight.
    @Entry var ticketsTurn = Date.distantPast
}

extension View {
    /// Everything the root hands down (``RootEnvironment``) — at the root, and
    /// again on a sheet presented from it. Nil, in a preview, hands nothing
    /// but the tint and the text sizes.
    ///
    /// With the app's tint and its text sizes, which a sheet presented from
    /// the root of a Mac's window lost with the rest: the reader's text size
    /// is followed up to xxxLarge and no further — see
    /// ``SwiftUI/View/scalingFont(size:weight:design:)`` — since past it, the
    /// accessibility sizes would have rows laid out side by side stack.
    @ViewBuilder
    func rootEnvironment(_ root: RootEnvironment?) -> some View {
        if let root {
            library(root.store)
                .environment(root.followed)
                .environment(root.venues)
                .environment(root.notices)
                .environment(root.opens)
                .environment(root.handoff)
                .environment(\.rootEnvironment, root)
                .tint(.brandTint)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        } else {
            tint(.brandTint)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
    }

    /// The store every screen reads the library through and writes it with —
    /// for the root of the app and for a preview.
    func library(_ store: EventStore) -> some View {
        environment(store)
    }
}

#if canImport(Playgrounds)
#Playground {
    _ = EventGroup.groups(of: PreviewData.events, filter: .upcoming, grouping: .date).map(\.label)
}
#endif
