import MusicKit
import SwiftUI

/// What the reader has planned around a kept event, on its sheet: their note
/// on it, the goods
/// sale at the hall (会場物販) — where it is told of (``GoodsNotice``), when
/// its queue tickets are handed out (``EventReminder``), and the queue tickets
/// they took (``QueueTicket``), all under the one heading — and, from the
/// event's day, its set list (``SetList``): a playlist in Apple Music, whose
/// songs open in the app (``ApplePlaylistView``), and apart from those the
/// page a QR code holds — several of each in the order the reader puts them
/// in (``ArrangeSetListsView``).
/// On an event gone by it stays, for what is written down afterwards, and
/// nothing on it comes as a notification.
///
/// **The note and the goods sale are one card, a line each** while nothing is
/// written for the sale; tapped, its times and queue tickets open under it in
/// the same card. The set list has a card of its own, being of the show rather
/// than of getting ready for it.
///
/// The sheets it opens are held by ``EventDetailView`` through these bindings,
/// since nothing may move the page while one is up (``EventSheetsHold``).
struct EventPlanCard: View {
    @Environment(EventStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    let event: Event
    /// The clock the sheet prints on.
    let clock: TimeDisplay
    @Binding var editing: EventReminder?
    @Binding var isPicking: Bool
    @Binding var isScanning: Bool
    @Binding var setListSheet: SetListSheet?
    /// Lets the page move again, once the last of its sheets has gone.
    let releaseHold: () -> Void
    /// Opens writing the note on the event.
    let writeNote: () -> Void
    /// Handed what was just deleted here, and how to put it back.
    let removed: (RemovalUndo) -> Void

    /// What a QR code being read is for: each list asks from its own button,
    /// and one camera and one picker serve them all.
    private enum CodeList {
        case queueTickets, setLists

        var addLabel: LocalizedStringKey {
            self == .queueTickets ? "Add Queue Ticket" : "Add Set List"
        }

        var addQuestion: LocalizedStringKey {
            self == .queueTickets ? "Add this queue ticket?" : "Add this set list?"
        }

        var whichQuestion: LocalizedStringKey {
            self == .queueTickets ? "Which code is your queue ticket?" : "Which code is the set list?"
        }

        var alreadyHeld: LocalizedStringKey {
            self == .queueTickets ? "This queue ticket is already on this event." : "This set list is already on this event."
        }

        var nothingFound: LocalizedStringKey {
            self == .queueTickets ? "Try again with a picture that shows the ticket's QR code clearly."
                : "Try again with a picture that shows the set list's QR code clearly."
        }

        var cameraPrompt: LocalizedStringKey {
            self == .queueTickets ? "Point the camera at the QR code on your queue ticket."
                : "Point the camera at the set list's QR code."
        }
    }

    /// The event whose goods sale was opened with nothing written for it yet.
    @State private var openedGoods: Event.ID?
    @State private var codeList = CodeList.queueTickets
    @State private var isReading = false
    /// The links a code held, until the reader has seen where they go.
    @State private var found: [URL] = []
    @State private var isAlreadyHeld = false
    /// The ticket whose number is being asked for, and what has been typed.
    @State private var numbering: QueueTicket?
    @State private var typedNumber = ""
    /// Whether that ticket was only just added: the moment it is in hand, and
    /// one that can be passed by.
    @State private var isNumberingNew = false
    /// Whether the goods sale's notice is being written, and what has been
    /// typed or pasted.
    @State private var isWritingNotice = false
    @State private var typedLink = ""
    /// Whether what was typed was not a link, which is said before the field
    /// comes back holding it.
    @State private var isNotALink = false
    /// Whether a playlist's link is being written, what has been typed or
    /// pasted, and whether that was no playlist's.
    @State private var isAddingPlaylist = false
    @State private var typedPlaylist = ""
    @State private var isNotAPlaylist = false

    var body: some View {
        let tracking = store.tracking(for: event)
        let showsGoods = tracking.hasGoodsSale || openedGoods == event.id
        // A set list comes out as the show ends, which is before any end
        // time printed can be trusted to have passed, so from the morning
        // of the day. One already kept stands wherever the event has moved.
        let showsSetLists = !tracking.setLists.isEmpty || event.dayHasCome()
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader(title: event.isUpcoming ? "event.plan" : "event.plan.past")
                noteRow(tracking.note)
                Divider()
                if showsGoods { goodsSale(tracking) } else { goodsRow }
            }
            .padding(18)
            .panel(cornerRadius: 28)
            if showsSetLists {
                setListPart(tracking)
                    .padding(18)
                    .panel(cornerRadius: 28)
            }
        }
        .padding(.horizontal, 18)
        .readsQRCodes(isPicking: $isPicking, isScanning: $isScanning, isReading: $isReading,
                      prompt: codeList.cameraPrompt, nothingFound: codeList.nothingFound,
                      closed: releaseHold, take: take)
        .alert("Already Added", isPresented: $isAlreadyHeld) {
            Button("OK") {}
        } message: {
            Text(codeList.alreadyHeld)
        }
        .alert("Queue Ticket Number",
               isPresented: Binding { numbering != nil } set: { if !$0 { numbering = nil } },
               presenting: numbering) { ticket in
            TextField("Number on Your Ticket", text: $typedNumber)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("Save") { store.setQueueTicketNumber(typedNumber, of: ticket.id, on: event) }
            Button(role: .cancel) {} label: {
                isNumberingNew ? Text("Not Now") : Text("Cancel")
            }
        }
        .alert("Sale Info", isPresented: $isWritingNotice) {
            // An example rather than a name: "Link" is the account's word.
            TextField("https://x.com/…" as String, text: $typedLink)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Save", action: saveNotice)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Paste the link to the post announcing the goods sale.")
        }
        .alert("Not a Link", isPresented: $isNotALink) {
            Button("Try Again") { isWritingNotice = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Paste a web link, such as one copied from a post on X.")
        }
        .alert("Apple Music Playlist", isPresented: $isAddingPlaylist) {
            TextField("https://music.apple.com/…" as String, text: $typedPlaylist)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Save", action: savePlaylist)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Paste the playlist's link. In Apple Music, choose Share, then Copy Link.")
        }
        .alert("Not a Playlist Link", isPresented: $isNotAPlaylist) {
            Button("Try Again") { isAddingPlaylist = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Paste the link to a shared playlist in Apple Music. It starts with music.apple.com.")
        }
    }

    // MARK: - The note and the goods sale

    /// The reader's note, whole, or a way to write one.
    private func noteRow(_ note: String) -> some View {
        Button(action: writeNote) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                name("Notes")
                Group {
                    if note.isEmpty {
                        Text("Add").fontWeight(.medium).foregroundStyle(Color.brandTint)
                    } else {
                        Text(verbatim: note).lineSpacing(2)
                    }
                }
                .scalingFont(size: 14.5)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                RowChevron()
            }
            .contentShape(.interaction, Rectangle().inset(by: -10))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(note.isEmpty ? Text("Add Note") : Text("Notes"))
        .accessibilityValue(Text(verbatim: note))
        .accessibilityAddTraits(.isButton)
    }

    /// The goods sale with nothing written for it, opening what can be.
    private var goodsRow: some View {
        Button {
            withAnimation(.snappy) { openedGoods = event.id }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                name("Goods Sale")
                Text("Add")
                    .scalingFont(size: 14.5, weight: .medium)
                    .foregroundStyle(Color.brandTint)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.down")
                    .scalingFont(size: 11, weight: .semibold)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(.interaction, Rectangle().inset(by: -10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Add Goods Sale"))
    }

    /// What a line is of, as wide as the wider of the two names, so that what
    /// is written beside them starts at one edge.
    private func name(_ title: LocalizedStringKey) -> some View {
        ZStack(alignment: .leading) {
            Text("Notes").hidden()
            Text("Goods Sale").hidden()
            Text(title)
        }
        .scalingFont(size: 14.5)
        .foregroundStyle(.secondary)
        .fixedSize()
    }

    private func goodsSale(_ tracking: Tracking) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Goods Sale")
                .scalingFont(size: 14.5)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                noticeRow(tracking.goodsNotice)
                // A time gone by dims without anyone touching the sheet.
                TimelineView(.everyMinute) { context in
                    VStack(spacing: 0) {
                        ForEach(ReminderKind.goods) { kind in
                            row(kind, written: tracking.goodsReminder(kind), at: context.date)
                        }
                    }
                }
                ForEach(tracking.queueTickets) { ticket in
                    row(ticket, position: tracking.queueTickets.count > 1
                            ? (tracking.queueTickets.firstIndex(of: ticket) ?? 0) + 1 : nil)
                }
                addCodeControl(for: .queueTickets) { addTicketLabel }
            }
            .padding(.bottom, -8)
        }
    }

    private func setListPart(_ tracking: Tracking) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Set List") {
                // With none kept, the row under it is the one way to add one.
                if !tracking.setLists.isEmpty {
                    addSetListControl {
                        addCodeLabel(for: .setLists)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    // A finger's width to tap, in the room the plus needs.
                    .padding(-7)
                }
            }
            if tracking.setLists.isEmpty {
                addSetListControl {
                    addSetListLabel("Add Set List", isReading: isReading && codeList == .setLists)
                }
                // The control's own label is read in place of the row's words.
                .accessibilityHint(Text("Only Apple Music playlists are counted in Songs Heard."))
            } else {
                setListRows(tracking.setLists)
            }
        }
    }

    /// Adds a set list any of the ways there are: the code the promoter puts
    /// up, or an Apple Music playlist of it.
    private func addSetListControl(@ViewBuilder label: () -> some View) -> some View {
        addCodeControl(for: .setLists, label: label) {
            Button("Add Apple Music Playlist", systemImage: "music.note.list") {
                typedPlaylist = ""
                isAddingPlaylist = true
            }
        }
    }

    // MARK: - The goods sale's times

    private func addLabel(symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Color.brandTint)
            .frame(width: 30, height: 30)
            .background(Color.brandTint.opacity(0.09), in: .circle)
            .contentShape(.circle)
    }

    /// A time of the sale: its name, and the time at the trailing edge — or
    /// Add Time where none is written. Either opens it on a sheet of its own.
    private func row(_ kind: ReminderKind, written: EventReminder?, at now: Date) -> some View {
        let isEventAhead = event.dayEnds > now
        // Dimmed against a time still to come; once the event is over there
        // are none, and the rows are a record to read.
        let isDimmed = written.map { isEventAhead && $0.date(in: event.timeZone) <= now } ?? false
        return Button {
            editing = written ?? EventReminder(kind: kind, for: event)
        } label: {
            HStack(spacing: 10) {
                Text(verbatim: kind.label)
                    .scalingFont(size: 14.5, weight: .semibold)
                    .foregroundStyle(isDimmed ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let written {
                    Text(verbatim: event.printedTime(of: written, on: clock))
                        .scalingFont(size: 15, weight: .bold)
                        .monospacedDigit()
                        .foregroundStyle(isDimmed ? .secondary : .primary)
                } else {
                    Text("Add Time")
                        .scalingFont(size: 14.5, weight: .medium)
                        .foregroundStyle(Color.brandTint)
                }
                RowChevron()
            }
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    // MARK: - The goods sale's notice

    /// Where the sale is told of: opened at a tap once written, Add Link
    /// until it is.
    @ViewBuilder
    private func noticeRow(_ notice: GoodsNotice?) -> some View {
        if let notice {
            linkRow(to: notice.link, detail: Self.shown(notice.link),
                    hint: "Opens the goods sale's notice") {
                deleteNotice()
            } title: {
                Text("Sale Info")
            } actions: {
                Button("Edit Link…", systemImage: "pencil") { writeNotice() }
            }
        } else {
            Button(action: writeNotice) {
                HStack(spacing: 10) {
                    Text("Sale Info")
                        .scalingFont(size: 14.5, weight: .semibold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Add Link")
                        .scalingFont(size: 14.5, weight: .medium)
                        .foregroundStyle(Color.brandTint)
                    RowChevron()
                }
                .padding(.vertical, 8)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }

    /// A link as its row prints it: no scheme, and nothing after the path —
    /// a post's link copied from X carries who shared it there.
    private static func shown(_ link: URL) -> String {
        let host = link.host() ?? ""
        let path = link.path()
        return path == "/" || path.isEmpty ? host : host + path
    }

    private func writeNotice() {
        typedLink = store.tracking(for: event).goodsNotice?.link.absoluteString ?? ""
        isWritingNotice = true
    }

    /// What was typed, as the notice — nothing typed takes it off — or, where
    /// it is not a link, said so with the field coming back as it was.
    private func saveNotice() {
        if typedLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if store.tracking(for: event).goodsNotice != nil { deleteNotice() }
        } else if let link = QRCodeLink.link(typed: typedLink) {
            store.setGoodsNotice(link, for: event)
        } else {
            isNotALink = true
        }
    }

    // MARK: - Deleting

    // At once, from a row's own menu, with the pill to put it back: the
    // queue ticket is on a slip the reader may have thrown away.

    private func deleteNotice() {
        let notices = store.tracking(for: event).goodsNotices
        withAnimation(.snappy) { store.removeGoodsNotice(from: event) }
        removed(RemovalUndo("Sale info deleted") { store.putBack(notices, on: event) })
    }

    private func delete(_ ticket: QueueTicket) {
        withAnimation(.snappy) { store.removeQueueTicket(ticket.id, from: event) }
        removed(RemovalUndo("Queue ticket deleted") { store.putBack(ticket, on: event) })
    }

    private func delete(_ setList: SetList) {
        withAnimation(.snappy) { store.removeSetList(setList.id, from: event) }
        removed(RemovalUndo("Set list deleted") { store.putBack(setList, on: event) })
    }

    // MARK: - What a QR code holds

    /// Asked from the button, so the dialog points at what opened it.
    private func addCodeControl<Label: View, Others: View>(
        for list: CodeList, @ViewBuilder label: () -> Label, @ViewBuilder others: () -> Others = { EmptyView() }
    ) -> some View {
        QRCodeMenu(isPicking: $isPicking, isScanning: $isScanning, isReading: isReading) {
            codeList = list
        } label: {
            label()
        } others: {
            others()
        }
        .accessibilityLabel(Text(list.addLabel))
        .confirmationDialog(found.count > 1 ? Text(list.whichQuestion) : Text(list.addQuestion),
                            isPresented: Binding { codeList == list && !found.isEmpty } set: { if !$0 { found = [] } },
                            titleVisibility: .visible) {
            ForEach(Array(zip(found, QRCodeLink.labels(tellingApart: found))), id: \.0) { link, label in
                Button {
                    add(link, to: list)
                } label: {
                    if found.count > 1 {
                        Text(verbatim: label)
                    } else {
                        Text(list.addLabel)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            // Each whole, whichever is picked: a code is whatever was printed,
            // and this is where the reader sees where it goes.
            Text(verbatim: found.map(\.absoluteString).joined(separator: "\n"))
        }
    }

    /// The last row under the goods sale, adding a queue ticket: a row's
    /// width to hit, since nothing above it names the list.
    private var addTicketLabel: some View {
        HStack(spacing: 10) {
            Text("Add Queue Ticket")
                .scalingFont(size: 14.5, weight: .semibold)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isReading && codeList == .queueTickets {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "qrcode.viewfinder")
                    .scalingFont(size: 15, weight: .semibold)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Color.brandTint)
        .padding(.vertical, 8)
        .contentShape(.rect)
    }

    @ViewBuilder
    private func addCodeLabel(for list: CodeList) -> some View {
        if isReading && codeList == list {
            ProgressView()
                .controlSize(.small)
                .frame(width: 30, height: 30)
        } else {
            addLabel(symbol: "plus")
        }
    }

    /// A page kept from a QR code, in the reader's browser. Beside it, the way
    /// to copy its link or take it out again, under anything else `actions` adds.
    private func linkRow<Title: View, Actions: View>(
        to link: URL, symbol: String? = nil, detail: String, hint: LocalizedStringKey, remove: @escaping () -> Void,
        @ViewBuilder title: () -> Title, @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) -> some View {
        keptRow(of: link, remove: remove) {
            Link(destination: link) {
                HStack(spacing: 10) {
                    if let symbol {
                        Image(systemName: symbol)
                            .scalingFont(size: 15, weight: .semibold)
                            .foregroundStyle(Color.brandTint)
                            .frame(width: 20)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        title()
                            .scalingFont(size: 14.5, weight: .semibold)
                            .monospacedDigit()
                        Text(verbatim: detail)
                            .scalingFont(size: 12)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.up.right")
                        .scalingFont(size: 11, weight: .semibold)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text(hint))
        } actions: {
            actions()
        }
    }

    /// A row for a kept link: `front`, which opens it, and the menu beside it.
    private func keptRow<Front: View, Actions: View>(
        of link: URL, remove: @escaping () -> Void,
        @ViewBuilder front: () -> Front, @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) -> some View {
        HStack(spacing: 10) {
            front()

            Menu {
                actions()
                Button("Copy Link", systemImage: "doc.on.doc") { UIPasteboard.general.url = link }
                Button("Delete", systemImage: "trash", role: .destructive, action: remove)
            } label: {
                Image(systemName: "ellipsis")
                    .scalingFont(size: 14, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .menuOrder(.fixed)
            .buttonStyle(.plain)
            .accessibilityLabel(Text("More"))
            // A finger's width to tap, in the room its dots need.
            .padding(-7)
        }
        .padding(.vertical, 8)
    }

    /// The page the code points at, where the queue stands, named by the number
    /// on the ticket where one is written down.
    private func row(_ ticket: QueueTicket, position: Int?) -> some View {
        linkRow(to: ticket.link,
                detail: "\(ticket.link.host() ?? ticket.link.absoluteString) · \(ticket.added.formatted(date: .omitted, time: .shortened))",
                hint: "Opens the queue status in your browser") {
            delete(ticket)
        } title: {
            if let number = ticket.number {
                Text("No. \(number)")
            } else if let position {
                Text("Queue Ticket \(position)")
            } else {
                Text("Queue Ticket")
            }
        } actions: {
            Button {
                askNumber(of: ticket, isNew: false)
            } label: {
                Label {
                    ticket.number == nil ? Text("Add Number…") : Text("Edit Number…")
                } icon: {
                    Image(systemName: "number")
                }
            }
        }
    }

    private func row(_ setList: SetList, position: Int?, detail: String, canArrange: Bool) -> some View {
        linkRow(to: setList.link, symbol: "music.note.list", detail: detail,
                hint: "Opens the set list in your browser") {
            delete(setList)
        } title: {
            if let position {
                Text("Set List \(position)")
            } else {
                Text("Set List")
            }
        } actions: {
            if canArrange { arrangeButton }
        }
    }

    // MARK: - The set list

    /// The playlists in Apple Music, and apart from them the pages a QR code
    /// held: only a playlist's songs are counted (``HeardSongs``), so where
    /// none is kept the way to add one stands in their place, saying so.
    private func setListRows(_ setLists: [SetList]) -> some View {
        let details = Dictionary(zip(setLists.map(\.id), QRCodeLink.details(of: setLists.map(\.link))),
                                 uniquingKeysWith: { first, _ in first })
        let playlists = setLists.compactMap { setList in ApplePlaylistLink(setList.link).map { (setList, $0) } }
        let pages = setLists.filter { ApplePlaylistLink($0.link) == nil }
        // Each kind in its own order: one is never put before the other.
        let canArrange = playlists.count > 1 || pages.count > 1
        return VStack(alignment: .leading, spacing: 0) {
            SetListKind(title: Text(verbatim: "Apple Music"))
            if playlists.isEmpty {
                addPlaylistRow
            } else {
                ForEach(playlists, id: \.0.id) { setList, link in
                    row(setList, playlist: link, detail: details[setList.id] ?? "", canArrange: canArrange)
                }
            }
            if !pages.isEmpty {
                SetListKind(title: Text("Links"))
                    .padding(.top, 10)
                // A playlist goes by its name, so only the pages are numbered.
                ForEach(pages, id: \.id) { setList in
                    row(setList, position: pages.count > 1 ? (pages.firstIndex(of: setList) ?? 0) + 1 : nil,
                        detail: details[setList.id] ?? "", canArrange: canArrange)
                }
            }
        }
    }

    /// Where the event keeps other set lists but no playlist: adding one, and
    /// why it is wanted.
    private var addPlaylistRow: some View {
        Button {
            typedPlaylist = ""
            isAddingPlaylist = true
        } label: {
            addSetListLabel("Add Apple Music Playlist")
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// The row that adds a set list, or a playlist: a cover still to come, and
    /// what a playlist is good for.
    private func addSetListLabel(_ title: LocalizedStringKey, isReading: Bool = false) -> some View {
        HStack(spacing: 10) {
            Group {
                if isReading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.brandTint)
                }
            }
            .frame(width: 40, height: 40)
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    .foregroundStyle(Color.brandTint.opacity(0.5))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .scalingFont(size: 14.5, weight: .semibold)
                    .foregroundStyle(Color.brandTint)
                Text("Only Apple Music playlists are counted in Songs Heard.")
                    .scalingFont(size: 12)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
    }

    private var arrangeButton: some View {
        Button("Arrange Set Lists", systemImage: "arrow.up.arrow.down") { setListSheet = .order }
    }

    /// A set list that is a playlist in Apple Music, by its own cover and name:
    /// its songs open on a sheet. Where they can't be had it is a link as any
    /// other, opening in Music.
    private func row(_ setList: SetList, playlist link: ApplePlaylistLink, detail: String,
                     canArrange: Bool) -> some View {
        let playlists = ApplePlaylists.shared
        let remove = { delete(setList) }
        return VStack(spacing: 0) {
            switch playlists.state(of: link) {
            case .read(let playlist):
                playlistRow(link, kept: setList.link, canArrange: canArrange, remove: remove) {
                    PlaylistCover(artwork: playlist.artwork, width: 40, cornerRadius: 8)
                } title: {
                    Text(verbatim: playlist.name)
                } detail: {
                    Text("Apple Music · ^[\(playlist.songs.count) song](inflect: true)")
                }
            case .waiting:
                playlistRow(link, kept: setList.link, canArrange: canArrange, remove: remove) {
                    PlaylistCover(artwork: nil, width: 40, cornerRadius: 8)
                } title: {
                    Text("Apple Music Playlist")
                } detail: {
                    Text(verbatim: detail)
                }
            case .unavailable:
                linkRow(to: setList.link, symbol: "music.note.list", detail: detail,
                        hint: "Opens the playlist in Apple Music", remove: remove) {
                    Text("Apple Music Playlist")
                } actions: {
                    if canArrange { arrangeButton }
                    // A Mac keeps the switch in System Settings.
                    if playlists.access == .denied, !isMac {
                        Button("Allow in Settings", systemImage: "gear") {
                            openURL(URL(string: UIApplication.openSettingsURLString)!)
                        }
                    }
                }
            }
        }
        // Asked again once the reader has allowed it, and on coming back to a
        // page left open. Asks nothing while the last answer stands.
        .task(id: PlaylistRead(access: playlists.access, isActive: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            await playlists.read(link)
        }
    }

    private struct PlaylistRead: Equatable {
        let access: MusicAuthorization.Status
        let isActive: Bool
    }

    private func playlistRow<Cover: View, Title: View, Detail: View>(
        _ link: ApplePlaylistLink, kept: URL, canArrange: Bool, remove: @escaping () -> Void,
        @ViewBuilder cover: () -> Cover, @ViewBuilder title: () -> Title, @ViewBuilder detail: () -> Detail
    ) -> some View {
        keptRow(of: kept, remove: remove) {
            Button {
                setListSheet = .songs(link)
            } label: {
                HStack(spacing: 10) {
                    cover()
                    VStack(alignment: .leading, spacing: 2) {
                        title()
                            .scalingFont(size: 14.5, weight: .semibold)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        detail()
                            .scalingFont(size: 12)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    RowChevron()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        } actions: {
            if canArrange { arrangeButton }
        }
    }

    /// What was typed, as a playlist of the event's — the moment to ask
    /// whether its songs may be read, since the reader has just asked for them.
    private func savePlaylist() {
        guard !typedPlaylist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard let playlist = QRCodeLink.link(typed: typedPlaylist).flatMap(ApplePlaylistLink.init) else {
            isNotAPlaylist = true
            return
        }
        let held = store.tracking(for: event).setLists.compactMap { ApplePlaylistLink($0.link)?.id }
        guard !held.contains(playlist.id) else {
            codeList = .setLists
            isAlreadyHeld = true
            return
        }
        store.addSetList(playlist.page, to: event)
        Task { await ApplePlaylists.shared.askForAccess() }
    }

    private func askNumber(of ticket: QueueTicket, isNew: Bool) {
        typedNumber = ticket.number ?? ""
        isNumberingNew = isNew
        numbering = ticket
    }

    /// Asks about what a code held — or says it held nothing new to add.
    private func take(_ links: [URL]) {
        let tracking = store.tracking(for: event)
        let held = Set(codeList == .queueTickets ? tracking.queueTickets.map(\.link) : tracking.setLists.map(\.link))
        let new = links.filter { !held.contains($0) }
        if new.isEmpty { isAlreadyHeld = true } else { found = new }
    }

    private func add(_ link: URL, to list: CodeList) {
        switch list {
        case .queueTickets:
            if let added = store.addQueueTicket(link, to: event) { askNumber(of: added, isNew: true) }
        case .setLists:
            store.addSetList(link, to: event)
        }
    }
}

/// Which kind of set list the rows under it are, inside the card.
private struct SetListKind: View {
    let title: Text

    var body: some View {
        title
            .kerning(0.35)
            .scalingFont(size: 11, weight: .semibold)
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
            .padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }
}
