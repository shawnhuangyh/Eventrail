import SwiftUI

/// The page a round's serial codes are put in from, as `LotteryCodes.dc.html`
/// draws it: the application page over them, what to put in next, and every
/// code with the groups it has gone in for.
///
/// A play guide takes one code for one group — DAY1 S席, DAY1 一般席, a pass
/// (``LotteryGroup``) — at a time, all on one page, so the same page is opened
/// once for each entry. Copy & Open copies the next code and opens it, and
/// coming back asks whether that entry went in; a group's chip under a code
/// marks it too, or takes that back. A code swiped either way is written again
/// or deleted (Shawn).
///
/// **Opened from outside the round's own page** (Shawn): from its line on the
/// event's sheet (``EventTicketCard``), from Tickets and Me, and from the
/// notification ahead of its deadline. Applying is what a round is gone back to
/// for, over and over, and what it is — its days, its choices — is written
/// once (``LotteryEntryView``); that page only takes the codes in.
///
/// **Written as answered**, unlike that page: an application made in the
/// browser is made, whatever becomes of the sheet, and the app may not be there
/// still when the reader comes back from the twelfth.
struct SerialCodesView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    /// The clock the days and the deadline are printed on.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue

    let event: Event
    /// Which round, by its id or a draw's of it, read as it stands with every
    /// drawing.
    let id: LotteryEntry.ID

    @State private var intake = CodeIntake()
    /// The code just deleted, while it can be put back.
    @State private var removal: RemovalUndo?
    /// Whether the round's own page is up over this one.
    @State private var isEditingRound = false
    /// The code copied last, which says so until another is or it is marked.
    @State private var copied: SerialCode.ID?
    /// The entry the application page was opened for, asked about on the way
    /// back.
    @State private var asking: CodeEntry?
    /// The code being written again, and what is typed for it.
    @State private var isEditing = false
    @State private var edited: SerialCode.ID?
    @State private var typed = ""

    /// What sets the page's parts apart, and one code from the next.
    private static let gap: CGFloat = 14
    private static let codeGap: CGFloat = 8

    private var round: LotteryEntry? { store.tracking(for: event).round(holding: id) }

    /// Makes one change to the round and writes it down.
    private func answer(_ edit: (inout LotteryEntry) -> Void) {
        var record = store.tracking(for: event)
        guard var round = record.round(holding: id) else { return }
        edit(&round)
        PassShows.order(&round, from: event, in: store)
        record.put(round, on: event.id)
        withAnimation(.snappy) { store.setTracking(record, for: event) }
    }

    private func copy(_ code: String, of id: SerialCode.ID) {
        UIPasteboard.general.string = code
        copied = id
    }

    /// Copies the entry's code and opens the application page on it.
    private func copyAndOpen(_ next: CodeEntry, at link: URL) {
        copy(next.code, of: next.codeID)
        openURL(link) { isOpened in
            if isOpened { asking = next }
        }
    }

    private func setEntered(_ isEntered: Bool, _ made: CodeEntry) {
        copied = nil
        answer { $0.setEntered(isEntered, code: made.codeID, for: made.group) }
    }

    var body: some View {
        NavigationStack {
            // Nothing to put in once the round is deleted, here or elsewhere.
            if let round { page(of: round) }
        }
        .onChange(of: round == nil) { _, isGone in
            if isGone { dismiss() }
        }
        .opensFromOutside()
    }

    private func page(of entry: LotteryEntry) -> some View {
        let groups = PassShows.groups(of: entry, from: event, in: store)
        let entries = entry.codeEntries
        let made = entries.count(where: \.isEntered)
        let next = entry.nextCodeEntry
        // A list, for the swipes on its codes.
        return List {
            Apart { pageRow(entry) }
                .codesRow(top: 8)
            if let next {
                Apart { nextCard(next, of: entry, among: groups) }
                    .codesRow(top: Self.gap)
            } else if !entries.isEmpty {
                Apart { doneCard(entries.count, of: entry) }
                    .codesRow(top: Self.gap)
            }
            if !entries.isEmpty {
                if groups.count > 1 {
                    Apart { groupsPanel(groups, of: entry) }
                        .codesRow(top: Self.gap)
                }
                Apart { progress(made: made, of: entries.count, in: entry) }
                    .codesRow(top: Self.gap)
                codeRows(entries, of: entry, next: next, among: groups)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        .contentMargins(.bottom, 40, for: .scrollContent)
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView("No Serial Codes", systemImage: "barcode.viewfinder",
                                       description: Text("Add the codes from photos of their slips, or paste them."))
            }
        }
        .undoPill($removal)
        .washBackground()
        .navigationTitle("Serial Codes")
        .navigationSubtitle(subtitle(entry, made: made, of: entries.count))
        .navigationBarTitleDisplayMode(.inline)
        .padNavigationBarOnMac()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark") { dismiss() }
                    .tint(.primary)
                    // Not while something stands over the page, which takes the
                    // key.
                    .keyboardShortcut(isCovered ? nil : .cancelAction)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Edit Lottery Entry", systemImage: "square.and.pencil") { isEditingRound = true }
                    .tint(.primary)
            }
            ToolbarItem(placement: .primaryAction) {
                CodePhotosMenu(intake: $intake) {
                    Label("Add Codes", systemImage: "plus")
                } others: {
                    Button("Paste", systemImage: "doc.on.clipboard") { intake.paste() }
                }
                .tint(.primary)
            }
        }
        .addsCodes($intake, to: entry, of: event) { answer($0) }
        .sheet(isPresented: $isEditingRound) {
            LotteryEntryView(event: event, tracking: store.tracking(for: event), entry: entry)
                .macSheetSize(.form)
        }
        .sheet(item: $asking) { made in
            EnteredQuestion(made: made, name: CodesText.name(of: made, among: groups),
                            host: entry.link?.host() ?? "",
                            next: entry.nextCodeEntry(besides: made).map { CodesText.name(of: $0, among: groups) }) {
                setEntered(true, made)
            }
        }
        .alert("Edit Code", isPresented: $isEditing) {
            TextField("Code", text: $typed)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
            Button("Cancel", role: .cancel) {}
            Button("Done") {
                let code = SerialCodeText.typed(typed)
                guard let edited, !code.isEmpty else { return }
                answer { $0.setCode(code, of: edited) }
            }
        } message: {
            Text("As it is printed, hyphens included.")
        }
        .sensoryFeedback(.success, trigger: copied) { _, copied in copied != nil }
    }

    /// Whether a sheet or a picker of this page's own stands over it.
    private var isCovered: Bool {
        isEditingRound || isEditing || asking != nil || intake.isPicking || intake.source != nil
    }

    /// The round, and how far it has come.
    private func subtitle(_ entry: LotteryEntry, made: Int, of count: Int) -> Text {
        Text("\(LotteryText.round(of: entry)) · \(Text("\(made) of \(count) entered"))")
    }

    // MARK: - The application page

    /// Where every code goes in, opened from here as often as it takes — or,
    /// with none written, the way to the round's page, which asks for it.
    @ViewBuilder
    private func pageRow(_ entry: LotteryEntry) -> some View {
        if let link = entry.link {
            Link(destination: link) {
                pageLabel(detail: pageDetail(link, of: entry)) {
                    Image(systemName: "arrow.up.right")
                        .scalingFont(size: 11, weight: .semibold)
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Opens in your browser"))
        } else {
            Button { isEditingRound = true } label: {
                pageLabel(detail: Text("Not set. Add it on the round’s page to open it from here.")) {
                    RowChevron()
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func pageLabel<Trailing: View>(detail: Text, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "link")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color.brandTint)
                .frame(width: 36, height: 36)
                .background(Color.brandTint.opacity(0.12), in: .rect(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Application Page")
                    .scalingFont(size: 14.5, weight: .semibold)
                detail
                    .scalingFont(size: 12)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .panel(cornerRadius: 22)
        .contentShape(.rect(cornerRadius: 22, style: .continuous))
    }

    /// "eplus.jp · 最速先行抽選 · Closes Nov 29, 23:59".
    private func pageDetail(_ link: URL, of entry: LotteryEntry) -> Text {
        let page = Text("\(Text(verbatim: link.host() ?? link.absoluteString)) · \(LotteryText.round(of: entry))")
        guard let closing = LotteryText.closing(of: entry, at: event, on: timeDisplay) else { return page }
        return Text("\(page) · \(closing)")
    }

    // MARK: - What to put in next

    private func nextCard(_ next: CodeEntry, of entry: LotteryEntry, among groups: [PassShows.Group]) -> some View {
        let isCopied = copied == next.codeID
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Next Up")
                    .textCase(.uppercase)
                    .kerning(0.5)
                    .scalingFont(size: 11, weight: .bold)
                Spacer(minLength: 0)
                if let show = groups.first(where: { $0.id == next.group })?.show {
                    Text(verbatim: "\(show.shown(on: timeDisplay).dayLine) · \(show.venue)")
                        .scalingFont(size: 12, weight: .semibold)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .foregroundStyle(Color.brandTint)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: CodesText.name(of: next, among: groups))
                    .scalingFont(size: 13, weight: .semibold)
                    .foregroundStyle(.secondary)
                Text(verbatim: next.code)
                    .kerning(1)
                    .scalingFont(size: 24, weight: .semibold, design: .monospaced)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .textSelection(.enabled)
            }
            HStack(spacing: 8) {
                Button { copy(next.code, of: next.codeID) } label: {
                    Label(isCopied ? "Copied" : "Copy Code", systemImage: isCopied ? "checkmark" : "doc.on.doc")
                        .foregroundStyle(Color.brandTint)
                        .modifier(NextButtonLook(fill: TicketForm.controlFill))
                }
                if let link = entry.link {
                    Button { copyAndOpen(next, at: link) } label: {
                        Label("Copy & Open", systemImage: "arrow.up.right.square")
                            .foregroundStyle(.white)
                            .modifier(NextButtonLook(fill: .solidTint))
                    }
                } else {
                    // With no page to come back from, said here.
                    Button { setEntered(true, next) } label: {
                        Label("Mark Entered", systemImage: "checkmark")
                            .foregroundStyle(.white)
                            .modifier(NextButtonLook(fill: .solidWon))
                    }
                }
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background {
            shape.fill(LinearGradient(colors: [.brandTint.opacity(0.14), .brandTint.opacity(0.06)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.strokeBorder(Color.brandTint.opacity(0.25), lineWidth: 0.5)
        }
    }

    private func doneCard(_ count: Int, of entry: LotteryEntry) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return HStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Color.solidWon, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Every entry is in")
                    .scalingFont(size: 15, weight: .bold)
                Text("\(Text("^[\(count) entry](inflect: true)")) · \(Text("Entries on the round set to \(entry.applications)"))")
                    .scalingFont(size: 12.5)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background {
            shape.fill(Color.trackAttended.opacity(0.1))
            shape.strokeBorder(Color.trackAttended.opacity(0.25), lineWidth: 0.5)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - What every code goes in for

    /// The round's groups, each put on every code or taken off them in one tap
    /// (``LotteryEntry/putCodes(in:)``, ``LotteryEntry/leaveCodesOut(of:)``);
    /// one code's own are in its menu.
    private func groupsPanel(_ groups: [PassShows.Group], of entry: LotteryEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(label: "Each Code Enters")
            FlowLayout(spacing: 8) {
                ForEach(groups) { group in
                    let count = entry.codes.count { $0.groups.contains(group.id) }
                    let isEvery = count == entry.codes.count
                    CodeTargetChip(name: group.name, coverage: isEvery ? .every : count > 0 ? .some : .none) {
                        copied = nil
                        answer {
                            if isEvery { $0.leaveCodesOut(of: group.id) } else { $0.putCodes(in: group.id) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .panel(cornerRadius: 24)
        }
        .padding(.top, 4)
    }

    // MARK: - Every code

    private func progress(made: Int, of count: Int, in entry: LotteryEntry) -> some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel(text: CodesText.count(of: entry))
                Spacer(minLength: 8)
                Text("\(made) of \(count) entered")
                    .scalingFont(size: 12, weight: .semibold)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 6)
            }
            ProgressView(value: Double(made), total: Double(max(count, 1)))
                .linearProgressAsOnPad()
                .tint(Color.trackAttended)
                .padding(.horizontal, 4)
                .accessibilityHidden(true)
        }
        .padding(.top, 4)
    }

    /// Every code, a panel each, as a swiped row leaves its place on its own.
    private func codeRows(_ entries: [CodeEntry], of entry: LotteryEntry, next: CodeEntry?, among groups: [PassShows.Group]) -> some View {
        let ofCode = Dictionary(grouping: entries, by: \.codeID)
        return ForEach(Array(entry.codes.enumerated()), id: \.element.id) { index, code in
            codeRow(code, number: index + 1, entries: ofCode[code.id] ?? [], next: next, among: groups)
                // Either way, and never by the swipe alone: a code gone takes
                // with it what it was marked as having gone in for.
                .swipeActions(edge: .trailing, allowsFullSwipe: false) { swipeButtons(for: code) }
                .swipeActions(edge: .leading, allowsFullSwipe: false) { swipeButtons(for: code) }
                .codesRow(top: Self.codeGap)
        }
    }

    @ViewBuilder
    private func swipeButtons(for code: SerialCode) -> some View {
        Button("Delete", systemImage: "trash", role: .destructive) { delete(code) }
            .tint(.red)
        Button("Edit", systemImage: "pencil") { edit(code) }
            .tint(Color.brandTint)
    }

    private func edit(_ code: SerialCode) {
        edited = code.id
        typed = code.code
        isEditing = true
    }

    /// At once, with the pill to put it back: a code is off a slip, and takes
    /// with it what it was marked as having gone in for.
    private func delete(_ code: SerialCode) {
        guard let index = round?.codes.firstIndex(where: { $0.id == code.id }) else { return }
        answer { $0.removeCode(code.id) }
        withAnimation(.snappy) {
            removal = RemovalUndo("Code deleted") { answer { $0.putBack(code, at: index) } }
        }
    }

    private func codeRow(_ code: SerialCode, number: Int, entries: [CodeEntry], next: CodeEntry?,
                         among groups: [PassShows.Group]) -> some View {
        let isNext = next?.codeID == code.id
        let isDone = code.isFinished
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Text(verbatim: "\(number)")
                    .font(.system(size: 11.5, weight: .bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(isDone || isNext ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                    .frame(width: 22, height: 22)
                    .background(isDone ? AnyShapeStyle(Color.solidWon)
                                : isNext ? AnyShapeStyle(Color.solidTint) : AnyShapeStyle(TicketForm.fieldFill),
                                in: .circle)
                Text(verbatim: code.code)
                    .kerning(0.6)
                    .scalingFont(size: 16, weight: .semibold, design: .monospaced)
                    .foregroundStyle(isDone ? .secondary : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                copyButton(code)
                moreButton(code, entries: entries, among: groups)
            }
            VStack(alignment: .leading, spacing: 2) {
                ForEach(entries) { made in
                    entryLine(made, isNext: made.id == next?.id, among: groups)
                }
            }
            .padding(.leading, 32)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .panel(cornerRadius: 22, tint: isNext ? Color.brandTint.opacity(0.06) : nil)
        .contentShape([.interaction, .contextMenuPreview], .rect(cornerRadius: 22, style: .continuous))
        .contextMenu { menu(for: code, entries: entries, among: groups) }
    }

    private func copyButton(_ code: SerialCode) -> some View {
        let isCopied = copied == code.id
        let tint: Color = isCopied ? .trackAttended : .brandTint
        return Button { copy(code.code, of: code.id) } label: {
            HStack(spacing: 5) {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 12, weight: .semibold))
                Text(isCopied ? "Copied" : "Copy")
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 11)
            .frame(height: 32)
            .background(tint.opacity(isCopied ? 0.12 : 0.1), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(isCopied ? Text("Copied") : Text("Copy Code"))
    }

    /// One group a code goes in for: its name, and the button that says it has
    /// gone in — or that it has, in words and no button. Taking that back is
    /// the code's ⋯, where a tap in passing can't do it.
    private func entryLine(_ made: CodeEntry, isNext: Bool, among groups: [PassShows.Group]) -> some View {
        let name = CodesText.group(made.group, among: groups)
        return HStack(spacing: 8) {
            Group {
                if isNext { Text("\(name) · Next") } else { Text(verbatim: name) }
            }
            .scalingFont(size: 13, weight: isNext ? .semibold : .medium)
            .foregroundStyle(isNext ? Color.brandTint : .secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if made.isEntered {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .heavy))
                        .accessibilityHidden(true)
                    Text("Entered")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(Color.trackAttended)
                .padding(.trailing, 4)
            } else {
                Button { setEntered(true, made) } label: {
                    Text("Mark Entered")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.brandTint)
                        .padding(.horizontal, 11)
                        .frame(height: 28)
                        .background(Color.brandTint.opacity(0.1), in: .capsule)
                        .widerTapArea()
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityLabel(Text("\(Text("Mark Entered")), \(name)"))
            }
        }
        .frame(minHeight: 34)
        .accessibilityElement(children: .contain)
    }

    /// Everything else done to a code, in sight: the swipe and the press held
    /// on it, which carry it again, are nowhere said.
    private func moreButton(_ code: SerialCode, entries: [CodeEntry], among groups: [PassShows.Group]) -> some View {
        Menu {
            menu(for: code, entries: entries, among: groups)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .background(TicketForm.fieldFill, in: .circle)
                .contentShape(.circle)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityLabel(Text("More"))
    }

    /// What a swipe does, what the code goes in for and the marks it has, from
    /// its ⋯, a long press, or a right-click on a Mac.
    @ViewBuilder
    private func menu(for code: SerialCode, entries: [CodeEntry], among groups: [PassShows.Group]) -> some View {
        Button("Edit Code", systemImage: "pencil") { edit(code) }
        ForEach(entries.filter(\.isEntered)) { made in
            Button { setEntered(false, made) } label: {
                Label {
                    if groups.count > 1 {
                        Text("Mark \(CodesText.group(made.group, among: groups)) as Not Entered",
                             comment: "In a serial code's menu: takes back that it has been put in for one show or class. The argument is which.")
                    } else {
                        Text("Mark as Not Entered")
                    }
                } icon: {
                    Image(systemName: "arrow.uturn.backward")
                }
            }
        }
        if groups.count > 1 {
            Section("Each Code Enters") {
                ForEach(groups) { group in
                    let isOn = code.groups.contains(group.id)
                    Toggle(group.name, isOn: Binding {
                        isOn
                    } set: { isOn in
                        // In the round's order, whichever was turned on last.
                        let chosen = groups.map(\.id).filter { $0 == group.id ? isOn : code.groups.contains($0) }
                        answer { $0.setCodeGroups(chosen, of: code.id) }
                    })
                    // One is always the answer.
                    .disabled(isOn && code.groups.count == 1)
                }
            }
        }
        Button("Delete Code", systemImage: "trash", role: .destructive) { delete(code) }
    }
}

private extension View {
    /// A row of the page, set `top` under the one before it.
    func codesRow(top: CGFloat) -> some View {
        bareRow(EdgeInsets(top: top, leading: 16, bottom: 0, trailing: 16))
    }
}

private struct NextButtonLook: ViewModifier {
    let fill: Color

    func body(content: Content) -> some View {
        content
            .font(.system(size: 15, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(fill, in: .capsule)
            .contentShape(.capsule)
    }
}

// MARK: - Back from the page

/// Whether the entry the application page was opened for went in, asked over
/// the codes on the way back from the browser, as `LotteryCodesBack.dc.html`
/// draws it. Not Yet leaves it the next.
private struct EnteredQuestion: View {
    @Environment(\.dismiss) private var dismiss

    let made: CodeEntry
    let name: String
    let host: String
    /// What comes after it, as a line names it; nil where it is the last.
    let next: String?
    let mark: () -> Void

    @State private var height: CGFloat = 280

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text("Back from \(host)")
                    .scalingFont(size: 12, weight: .semibold)
                    .foregroundStyle(.secondary)
                Text("Did \(name) go in?")
                    .scalingFont(size: 19, weight: .bold)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: made.code)
                    .kerning(0.6)
                    .scalingFont(size: 16, weight: .semibold, design: .monospaced)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(TicketForm.fieldFill, in: .rect(cornerRadius: 10, style: .continuous))
                Group {
                    if let next { Text("Next: \(next), on the same page.") } else { Text("That was the last entry.") }
                }
                .scalingFont(size: 12.5)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button { dismiss() } label: {
                    look(Text("Not Yet"), fill: TicketForm.fieldFill, ink: .primary)
                }
                .keyboardShortcut(.cancelAction)
                Button {
                    mark()
                    dismiss()
                } label: {
                    look(Label("Mark Entered", systemImage: "checkmark"), fill: .solidWon, ink: .white)
                }
                .keyboardShortcut(.defaultAction)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.top, 24)
        .padding(.bottom, 18)
        .frame(idealWidth: 420)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationSizing(.fitted)
        .opensFromOutside()
    }

    private func look(_ label: some View, fill: Color, ink: Color) -> some View {
        label
            .font(.system(size: 16, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(ink)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(fill, in: .capsule)
            .contentShape(.capsule)
    }
}

// MARK: - Words

/// How a round's codes are named, on its page and on theirs.
enum CodesText {
    /// "6 codes · 18 entries", or the codes alone on a round of one group,
    /// where each is one.
    static func count(of entry: LotteryEntry) -> Text {
        let codes = Text("^[\(entry.codes.count) code](inflect: true)")
        guard entry.groups.count > 1 else { return codes }
        return Text("\(codes) · \(Text("^[\(entry.codeEntries.count) entry](inflect: true)"))")
    }

    /// "Code 3 for DAY2 S席", or "Code 3" on a round of one group.
    static func name(of made: CodeEntry, among groups: [PassShows.Group]) -> String {
        guard groups.count > 1 else { return String(localized: "Code \(made.number)") }
        return String(localized: "Code \(made.number) for \(group(made.group, among: groups))")
    }

    /// A group as the round's page names it among the others
    /// (``PassShows/groups(of:from:in:)``).
    static func group(_ id: LotteryGroup.ID, among groups: [PassShows.Group]) -> String {
        groups.first { $0.id == id }?.name ?? "—"
    }
}

#Preview {
    let store = EventStore.preview
    let event = PreviewData.events[0]
    let entry: LotteryEntry = {
        var entry = LotteryEntry(round: LotteryRound.earliest.rawValue)
        entry.link = URL(string: "https://eplus.jp/")
        entry.addCodes(["A3F9-K27Q-PX4M", "H8WD-2LZR-6C9T"], for: [event.id])
        return entry
    }()
    store.setTracking(Tracking(lotteries: [entry]), for: event)
    return SerialCodesView(event: event, id: entry.id)
        .library(store)
}
