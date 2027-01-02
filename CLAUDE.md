# CLAUDE.md

The map, the rules that span files, and the traps. Detail lives in the doc comments beside the code; features are in [docs/overview.md](docs/overview.md). Keep this file short: no history, no rationale, no screen descriptions.

## Project

Eventrail is an iPhone/iPad SwiftUI app, run on the Mac through Catalyst. It reads Eventernote's public pages and keeps the reader's own record of events, tickets and lotteries. No dependencies.

- Targets: `Eventrail` (app), `EventrailWidgets` (Live Activity, widgets), `EventrailWatch`, `EventrailWatchWidgets` (complications), `EventrailTests`. [Shared/](Shared/) is compiled into all but the tests.
- [Model/](Eventrail/Model/): `EventStore` is the `@Observable` that **every write goes through and every screen reads**. `Event` is Eventernote's facts, `Tracking` the reader's record.
- [Services/](Eventrail/Services/): site reading, hall placing, persistence, weather, calendar, notifications, backup, Spotlight, watch and widget links.
- [Views/](Eventrail/Views/): one file per screen, rooted in `RootView`. A part two screens draw goes in [Components/](Eventrail/Views/Components/).
- [Intents/](Eventrail/Intents/): App Intents.

## Build and test

```bash
xcodebuild -scheme Eventrail -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build
xcodebuild -scheme Eventrail -destination 'platform=macOS,variant=Mac Catalyst,arch=arm64' CODE_SIGNING_ALLOWED=NO build
xcodebuild test -scheme Eventrail -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
# one test: add '-only-testing:EventrailTests/TrackingTests/someTest()'
```

- **Name a single test with its `()`**, or nothing runs and it still says `TEST SUCCEEDED`.
- Xcode 27 has no `Simulator.app`: use `xcrun simctl`, or `open -b com.apple.dt.Devices`.
- Tests cover pure logic only: never the network, iCloud, EventKit or MapKit.
- The repository is public: never commit a real ticket or a holder's details. Strip temporary `#if DEBUG` hooks.

## Branches and commits

- Work on `main`. Every push is an internal TestFlight build, so **build iOS and Catalyst first**; nothing else checks.
- `release` is the external build, advanced only by a pull request from `main` titled `release: <summary>`. **Never open or merge it unasked, and never push to `release`.** A hotfix branches off `release` and goes into both.
- Commit subjects: `<type>: <imperative summary>` (`feat`, `fix`, `docs`, `test`, `refactor`, `perf`, `chore`). Pull requests are in English.
- Deploy a new CloudKit column to Production in the Console **before** pushing it.

## Platform

- iOS/iPadOS/watchOS 26.0. Fence Mac-excluded code with `#if targetEnvironment(macCatalyst)`, not `os(macOS)`.
- Swift 6, main-actor by default: mark off-main work (`nonisolated`, `@concurrent`, actors).
- Folders are synchronized groups: don't edit `project.pbxproj` to add files. Use build settings over plist keys.
- **Dates the app counts, keeps or compares are Gregorian** (`Calendar.gregorian(in:)`), never `Calendar.current`, in tests too.
- Strings are in catalogs, in en, ja, zh-Hans and zh-Hant. Add keys by hand to the widgets', watch's and App Shortcuts catalogs.
- **Nothing asks for location, contacts or the microphone**; flag a feature that would. Never ask for notifications at launch. Apple Music is asked for only as the reader adds a playlist, opens one or taps Allow Access on the Passport.
- Keep the Mac's sandbox settings under `[sdk=macosx*]`.
- **Five hosts only**: `www.eventernote.com`, `eventernote.s3.amazonaws.com`, `msearch.gsi.go.jp`, `nominatim.openstreetmap.org`, `api.frankfurter.dev`. Ask before adding one. Other pages open as links in the browser; the weather comes through WeatherKit, and a set list's playlist through MusicKit (`ApplePlaylists`), held in memory and never stored.
- The credits to 国土地理院 and OpenStreetMap in `AboutView` are a condition of use; so are Apple Weather's mark and sources link wherever a forecast is shown.

## Reading Eventernote

- **The User-Agent must contain `iPhone`**: every selector is the smartphone template's. GETs only, no login or cookie.
- **The site refuses a fast asker.** The app reads by itself only what is past `Freshness.window`; a refresh by hand always reads. Pace requests, and stop at a 429 or 503.
- Accessors are failable: a changed template drops a field, never misreads one. A failed read never costs what was held.
- Times are a wall clock at the hall, read on Tokyo time until the hall's zone is known (`Event.published(in:)`). `Event.shown(on:)` is for formatting only.
- Listing rows carry no times, head count or address: keep those optional. Reading more of an event's page means bumping `Event.currentDetailFormat`.
- No performer portrait or hall photograph is published; don't look for one.
- The app's own read of the linked account only adds. Only an import the reader asks for restores what they removed.
- Open signed-in pages with `Link`, not `SFSafariViewController`. Draw flyers with `CachedImage`, never `AsyncImage`.

## The reader's record

- **Interest and attendance are not fields.** Attended is a ticket held once the day is over (`EventStore.hasAttended`).
- A ticket is a round won, and paid where a payment is written (`holdsTicket`). Read `outcome`, never `result`; `ticketClass`, never `seatClass`.
- **Every round, drawn or first come, is on the event's one tickets card** (`EventTicketCard`), with one way to add either. What is done about a round opens from its lines there, never from inside another page: its page (`LotteryEntryView`) says what it is and ends at its result; its serial codes are put in on `SerialCodesView`; payment and pickup are `TicketTodoSheet`'s; the seat and price `TicketDetailsView`'s.
- `price` is what a ticket prints and what is owed. What a round cost beside it, a lottery's cost or a resale (リセール) markup, is the round's (`extraCost`), shared evenly among its shows; what was spent, both together, is `TicketSpending`. Whether a lottery's cost is counted in it is the reader's, on the Passport (`countsLotteryCostKey`), and the event's card prints it beside the price; a markup always is.
- To-dos (`TicketTodo`, `TicketRound`) are read off the rounds, never stored.
- A round is applied for in **groups, each drawn apart** (`LotteryGroup`): one show's or a pass's, with its own choices, result and payment, and all of them the round's one count (`applications`); of one show's groups, one is won, and the Passport counts them as one round. `Tracking.lotteries` is the rounds as written; read how they went off `Tracking.draws`, and write through `updatingLottery`. A serial code goes in for groups. Only a pass is counted once (`SharedRounds.owners`, `Tracking.counted(on:owners:)`).
- Rounds, classes and places are stored as printed; show them through `label`, `badge`, `TicketNames` and `PlaceNames`.
- **Count performers through `PerformerGroups`** (`names(on:counting:)`), never the bill alone: a group and the members the reader named are counted once, by group or by member (`PerformerCounting`).
- Every way out of the library asks first, through `confirmingRemoval`.
- **A new field** on `Event`, `Tracking`, `FollowingRead` or `PerformerProfile` needs a column with a default, its accessor, `decodeIfPresent` and, on `Tracking`, a `Tracking.Field`. A new list on `Tracking` follows `unsaid`. Bump `LibraryBackup.currentFormat`.

## Persistence and sync

SwiftData with its own CloudKit mirroring. **Don't add a merge layer**: CloudKit settles a record whole, by arrival, so rows are cut by who writes them.

- `LibraryEntry` is what the reader owns, `LibraryEvent` the site's facts (never emptied or deleted), `LibraryLottery` a round, `LibraryPlanItem` a plan item, `FollowingReadMark` a date read, `FollowArrangement` the followed performers' order, `LibrarySettings` the account, rounds and groups.
- What is written often, or by the app itself, goes in `LibraryRecents`, never on `LibrarySettings`: a device that is behind would send its older groups along.
- **The schema only grows**: defaults on every column, nothing `.unique`, removed or renamed, no `.allowsCloudEncryption`.
- A removal is a flag, never a deleted row. Write only what moved. Reading a page never writes the reader's entry.
- What this build can't read is never overwritten or taken for a removal.
- Duplicate rows are expected; `deduplicate(in:)` keeps the same one on every device.
- **One store per process**, from `Launch.shared`: a second mirror of the file fails (134422).
- Don't reopen the container to force a fetch.
- An import is read only where the store's history shows somebody else wrote (`LibraryHistory`), so whatever writes to the store signs itself `LibraryHistory.author` — and reindexes by itself if it is not the main context.
- It is read a moment after it ends: an `EventStore` write calls `database.takeImport()` before it looks at a row, and an edit of an event `takeDeletions()` as it begins, never with a row in hand.
- Restore backups with `restoring(_:)`, not `merging(_:)`. The backup type conforms to `public.data`, not `public.archive`.
- Device-only findings go in a `KeptFile`; `UserDefaults` holds settings only.
- An event's Edit History (`EditHistories`) is recorded only in `EventStore.apply`, never synced, and left alone by Clear Cache: the site can't be asked for an old version again.

## Performance

- No `@Query`, and no view reads a row: use `EventStore`'s lists. A cache read from a view must also read its counter (`revision`, `marksRevision`, `clocksRevision`, `landings`).
- Following asks its rows their clocks again only as a `clocksRevision` moves (`EventStore`, `VenueRegions`, `VenuePlaces`): whatever moves what `hallZone` answers counts it on, and an event's row is written through `EventStore.write(_:into:)`.
- Modifiers on a `List` row resolve to one view type: no `if`. Keep scroll-driven state out of a screen's `@State`.
- Cards on a page are flat panels (`panel`, `capsulePanel`): no glass, material or shadow.
- Cards on the event sheet, Me, the Passport and a round's page go in `Apart`, or a device's stack overflows. The Simulator never shows it.

## Halls

- `VenuePlaces` asks Apple Maps, then the GSI register, then OpenStreetMap (off by default; asked nothing while off, and never by an import).
- **Maps throttles bulk searches**: a hall is looked up when its event opens, on arrival, or from Settings. Lists, the Passport and the calendar only read placings.
- Apple Maps' answer is never replaced by a lesser one.
- A forecast is held in memory only, never stored. WeatherKit's days may start at the reader's midnight, not the hall's: take one through `DayForecast.day(startingAt:in:)`, and never ask `.daily` by dates.
- Mainland China's Maps has no Japanese halls and draws in GCJ-02; `MainlandOffset` shifts what is drawn, never what is stored.

## Notifications, Live Activity, widgets, watch, calendar

- iOS keeps 64 pending notifications, shared out by the `limit`s of `LotteryReminder`, `ReminderAlert`, `ActivityReminder` and `OnThisDayReminder`. Build new ones through `ScheduledAlerts`, with the switch in `NotificationSettingsView`.
- An interval trigger's `nextTriggerDate()` counts from when it is asked: compare `ScheduledAlert.moment`.
- Nothing can push to the Live Activity: the extension draws every stage and masks each with a `Gate`. Use system timers, since other relative date formats don't update on iOS 27. Keep it under 160 pt tall, and check it on a real iPhone.
- Extensions never open the store: widgets read `WidgetLink`'s copy, the watch `WatchLink`'s (64 KB at most). Decode both key by key.
- Extension colours are copies of the app's: change both.
- Spotlight and App Intents carry public facts only, never `Tracking`.
- What opens from outside goes through `OutsideOpens`; every sheet's root carries `.opensFromOutside()`.
- **The calendar mirror deletes what it doesn't know**: never loosen `adoptableCalendar()` to a title match.

## SwiftUI traps

- No control in `ToolbarItemPlacement.largeTitle`: it takes no taps.
- From a page pushed by `navigationDestination(item:)`, push the next one the same way: a value link there opened nothing where the stack has a `path`.
- Prefer `sheet(item:)`: `sheet(isPresented:)` opened on stale content.
- In a `List`, push through the stack's `path`, not a `NavigationLink`.
- Put `.refreshable` on the `List`, inside the sheet modifiers, with the read in its own `Task`.
- `ImageRenderer` draws maps and scroll views blank.
- SwiftUI asks for colours off the main thread while it animates: make a `UIColor { traits in }` in something `nonisolated` (`SeatShade`), or it crashes.

## The Mac app, iPad and Duo

- One set of screens: branch on `isMac` ([OnTheMac.swift](Eventrail/Views/Components/OnTheMac.swift)) only for width.
- A new sheet needs `macSheetSize(_:)` (not `.presentationSizing(.page)`, which crashes), Escape on its close button and `padNavigationBarOnMac()`; one from the window's root also needs `rootEnvironment(_:)`.
- A new swipe action also goes in `contextMenuOnMac(_:)`. A new picking list needs `listSelection()`, `pickingEditMode(_:)` and `pickedByClickOnMac`.
- The fold is read through `Fold`, never assumed. Lists open events with `eventPane(_:)`, and every such stack registers `venueDestination()` at its root.
- Search a list beside its event through `listSearch`, not `.searchable` in the bar's drawer: that field is as wide as the screen and covers the event.
- Run Mac checks under a separate bundle id, never the reader's container.
