import PhotosUI
import SwiftUI

/// The serial codes found in the photos picked, or in what was pasted, looked
/// over before any joins the round, as `LotteryCodesScan.dc.html` draws it:
/// the photos, the one picked shown large with each code it held boxed; every
/// code found, those that say something against themselves saying it
/// (``CodeFinds/Note``); and which of the round's groups each goes in for
/// (``LotteryEntry/groups``) — all of them, to begin with.
///
/// A show more is added to it as its page adds one (``PassShowPicker``), with
/// its groups. Nothing is written here: Add hands back the change to make to
/// the round as it then stands (``LotteryEntry/takeCodes(from:since:on:)``).
///
/// The photos are read on the device (``SerialCodeScanner``) and go with the
/// sheet.
struct AddCodesView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// The clock a show's day is printed on.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue

    let source: CodeSource
    let event: Event
    let add: ((inout LotteryEntry) -> Void) -> Void

    /// The round, shows added to it here, and as it was when this opened.
    @State private var round: LotteryEntry
    @State private var original: LotteryEntry
    @State private var finds: CodeFinds
    @State private var pictures: [CodePicture] = []
    /// The picture shown large.
    @State private var shown: CodePicture.ID?
    /// How many pictures are still to be read, and whether the first of them
    /// were started on, and got through.
    @State private var unread = 0
    @State private var hasStarted = false
    @State private var hasReadSource = false
    /// The groups these codes don't go in for.
    @State private var leftOut: Set<LotteryGroup.ID> = []
    @State private var isAddingShow = false
    /// More photos, picked from here.
    @State private var intake = CodeIntake()
    /// The code being written again, and what is typed for it.
    @State private var isEditing = false
    @State private var edited: CodeFinds.Find.ID?
    @State private var typed = ""

    init(source: CodeSource, to round: LotteryEntry, of event: Event,
         add: @escaping ((inout LotteryEntry) -> Void) -> Void) {
        self.source = source
        self.event = event
        self.add = add
        _round = State(initialValue: round)
        _original = State(initialValue: round)
        _finds = State(initialValue: CodeFinds(held: round.codes.map(\.code)))
    }

    private var isReading: Bool { unread > 0 || !hasReadSource }

    private var groups: [PassShows.Group] { PassShows.groups(of: round, from: event, in: store) }

    /// What these codes go in for.
    private var chosen: [LotteryGroup.ID] { groups.map(\.id).filter { !leftOut.contains($0) } }

    private func save() {
        var edited = round
        edited.addCodes(finds.picked, for: chosen)
        add { $0.takeCodes(from: edited, since: original, on: event.id) }
        dismiss()
    }

    var body: some View {
        let rows = finds.rows
        let picked = rows.count(where: \.isPicked)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !pictures.isEmpty || unread > 0 { Apart { strip } }
                    if let picture = pictures.first(where: { $0.id == shown }) {
                        CodePicturePanel(picture: picture)
                    }
                    if !rows.isEmpty {
                        Apart { foundSection(rows, picked: picked) }
                        Apart { groupsSection(picked: picked) }
                    }
                }
                // As wide as the page with nothing in it too: a scroll view is
                // as wide as what it holds, and so is what is laid over it.
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            // The page grows as each photo is read, under where the reader is.
            .defaultScrollAnchor(.top, for: .sizeChanges)
            .overlay {
                if rows.isEmpty { nothingYet }
            }
            .washBackground()
            .navigationTitle("Add Codes")
            .navigationSubtitle(subtitle(rows.count))
            .navigationBarTitleDisplayMode(.inline)
            .padNavigationBarOnMac()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                        .tint(.primary)
                        .keyboardShortcut(isAddingShow || intake.isPicking ? nil : .cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        Text("Add \(picked)")
                            .font(.system(size: 15, weight: .semibold))
                            .monospacedDigit()
                    }
                    // Filled, as every page's checkmark is: the tint alone
                    // coloured the words, too dark to read in dark mode.
                    .buttonStyle(.glassProminent)
                    .tint(.solidTint)
                    .disabled(picked == 0 || isReading)
                }
            }
            .takesCodePhotos($intake)
            .sheet(isPresented: $isAddingShow) {
                PassShowPicker(event: event, excluding: Set(round.shows)) { show in
                    // Held so saving the round can add it to the library, as
                    // the round's own page does.
                    store.remember([show])
                    round.addShow(show.id, besides: event.id)
                    PassShows.order(&round, from: event, in: store)
                }
                .macSheetSize(.form)
            }
            .alert("Edit Code", isPresented: $isEditing) {
                TextField("Code", text: $typed)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                Button("Cancel", role: .cancel) {}
                Button("Done") {
                    let code = SerialCodeText.typed(typed)
                    if let edited, !code.isEmpty { finds.write(code, edited) }
                }
            } message: {
                Text("As it is printed, hyphens included.")
            }
        }
        // Looked over and corrected, the codes are not to go with a slip of
        // the thumb.
        .interactiveDismissDisabled(!rows.isEmpty)
        .opensFromOutside()
        .task {
            guard !hasStarted else { return }
            hasStarted = true
            // A task of its own: the camera opened over the page while the
            // photos were still being read took the page's own with it, and
            // coming back read them from the first again.
            Task {
                await read(source)
                hasReadSource = true
            }
        }
        .onChange(of: intake.source?.id) {
            guard let more = intake.source else { return }
            intake.source = nil
            Task { await read(more) }
        }
    }

    /// "3 photos · 8 codes found".
    private func subtitle(_ count: Int) -> Text {
        if isReading { return Text("Reading…") }
        let codes = Text("^[\(count) code](inflect: true) found")
        return pictures.isEmpty ? codes : Text("\(photoCount) · \(codes)")
    }

    private var photoCount: Text { Text("^[\(pictures.count) photo](inflect: true)") }

    @ViewBuilder
    private var nothingYet: some View {
        if isReading {
            // The photos still being read turn in the strip.
            if unread == 0 { ProgressView() }
        } else {
            ContentUnavailableView {
                Label("No Codes Found", systemImage: "text.viewfinder")
            } description: {
                if pictures.isEmpty {
                    Text("There is no serial code in what you copied.")
                } else {
                    Text("Try again with a photo that shows the codes clearly.")
                }
            }
            // Under the photos, which stay in sight.
            .padding(.top, pictures.isEmpty ? 0 : 280)
        }
    }

    // MARK: - Reading

    /// Reads the pictures one at a time, each code joining the list as its
    /// picture is read, or the codes out of what was pasted.
    private func read(_ source: CodeSource) async {
        switch source.kind {
        case .text(let text):
            finds.finds += text.split(whereSeparator: \.isNewline)
                .flatMap { SerialCodeText.codes(in: String($0)) }
                .map { CodeFinds.Find(code: $0.code) }
        case .pages(let pages):
            unread += pages.count
            for page in pages { await read(page) }
        case .photos(let photos):
            unread += photos.count
            for photo in photos { await read(try? await photo.loadTransferable(type: Data.self)) }
        }
    }

    private func read(_ data: Data?) async {
        defer { unread -= 1 }
        guard let data, let (picture, codes) = await SerialCodeScanner.read(data) else { return }
        withAnimation(.snappy) {
            pictures.append(picture)
            if shown == nil { shown = picture.id }
            finds.finds += codes.map {
                CodeFinds.Find(code: $0.code, picture: pictures.count, doubts: $0.doubts)
            }
        }
    }

    // MARK: - The photos

    private var strip: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(pictures.enumerated()), id: \.element.id) { index, picture in
                    let isShown = picture.id == shown
                    Button {
                        withAnimation(.snappy) { shown = picture.id }
                    } label: {
                        Image(decorative: picture.image, scale: 1)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 58, height: 58)
                            .clipShape(shape)
                            .overlay {
                                shape.strokeBorder(isShown ? AnyShapeStyle(Color.brandTint) : AnyShapeStyle(.quaternary),
                                                   lineWidth: isShown ? 2.5 : 0.5)
                            }
                            .contentShape(shape)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Photo \(index + 1)"))
                    .accessibilityAddTraits(isShown ? .isSelected : [])
                }
                ForEach(0..<max(unread, 0), id: \.self) { _ in
                    shape.fill(.quaternary)
                        .frame(width: 58, height: 58)
                        .overlay { ProgressView().controlSize(.small) }
                }
                CodePhotosMenu(intake: $intake) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Color.brandTint)
                        .frame(width: 58, height: 58)
                        .overlay {
                            shape.strokeBorder(Color.brandTint.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        }
                        .contentShape(shape)
                }
                .accessibilityLabel(Text("Add Photos"))
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    // MARK: - The codes found

    private func foundSection(_ rows: [CodeFinds.Row], picked: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                if pictures.isEmpty {
                    SectionLabel(label: "Found in What You Copied")
                } else {
                    SectionLabel(text: Text("Found in ^[\(pictures.count) photo](inflect: true)"))
                }
                Spacer(minLength: 8)
                Text("\(picked) picked")
                    .scalingFont(size: 12, weight: .semibold)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 6)
            }
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    findRow(row)
                        .overlay(alignment: .top) {
                            if row.number > 1 { Divider().padding(.leading, 46) }
                        }
                }
            }
            .panel(cornerRadius: 24)
        }
        .padding(.top, 4)
    }

    private func findRow(_ row: CodeFinds.Row) -> some View {
        let isDoubtful = if case .doubtful = row.note { true } else { false }
        return HStack(spacing: 12) {
            Button {
                finds.pick(!row.isPicked, row.id)
            } label: {
                HStack(spacing: 12) {
                    SelectionMark(isSelected: row.isPicked)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: row.find.code)
                            .kerning(0.6)
                            .scalingFont(size: 15.5, weight: .semibold, design: .monospaced)
                            .foregroundStyle(row.isPicked ? .primary : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        if let caption = caption(of: row) {
                            caption
                                .scalingFont(size: 11.5, weight: isDoubtful ? .semibold : .regular)
                                .foregroundStyle(isDoubtful ? AnyShapeStyle(Color.trackTicket) : AnyShapeStyle(.secondary))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!row.canBePicked)
            .accessibilityAddTraits(row.isPicked ? .isSelected : [])
            .sensoryFeedback(.selection, trigger: row.isPicked)
            if isDoubtful {
                Button { edit(row.find) } label: {
                    Text("Edit")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.trackTicket)
                        .padding(.horizontal, 11)
                        .frame(height: 30)
                        .background(Color.trackTicket.opacity(0.12), in: .capsule)
                        .widerTapArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Edit Code"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(.rect)
        // Any of them can have been misread.
        .contextMenu {
            Button("Edit Code", systemImage: "pencil") { edit(row.find) }
        }
    }

    private func edit(_ find: CodeFinds.Find) {
        edited = find.id
        typed = find.code
        isEditing = true
    }

    /// Which photo a code was in, and what is said of it.
    private func caption(of row: CodeFinds.Row) -> Text? {
        let note: Text? = switch row.note {
        case .sameAs(let number): Text("Same as code \(number), left out")
        case .held: Text("Already on this round")
        case .odd: Text("Not shaped like the others")
        case .doubtful([.zero]): Text("Check it: 0 or O?")
        case .doubtful([.one]): Text("Check it: 1, I or l?")
        case .doubtful(let doubts): Text("Check it: \(doubts.map(Self.pair).formatted(.list(type: .and, width: .narrow)))")
        case nil: nil
        }
        let photo = row.find.picture.map { Text("Photo \($0)") }
        switch (photo, note) {
        case let (photo?, note?): return Text("\(photo) · \(note)")
        default: return photo ?? note
        }
    }

    /// The characters of a doubt side by side, "q/g".
    private static func pair(_ doubt: SerialCodeText.Doubt) -> String {
        switch doubt {
        case .zero: "0/O"
        case .one: "1/I/l"
        case .either(let one, let other): "\(one)/\(other)"
        }
    }

    // MARK: - The groups they go in for

    /// One application takes one code for one group, so a code good for DAY1
    /// S席 and for DAY2 S席 is two of them.
    private func groupsSection(picked: Int) -> some View {
        let groups = groups
        let chosen = chosen.count
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(label: "Each Code Enters")
            VStack(alignment: .leading, spacing: 10) {
                FlowLayout(spacing: 8) {
                    ForEach(groups) { group in
                        chip(group, isOnly: groups.count == 1)
                    }
                    Button { isAddingShow = true } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .bold))
                                .accessibilityHidden(true)
                            Text("Add Show")
                        }
                        .foregroundStyle(Color.brandTint)
                        .modifier(CodeTargetChip.Look(fill: Color.brandTint.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                }
                Text("^[\(chosen) entry](inflect: true) per code · \(chosen * picked) in all, entered one at a time")
                    .scalingFont(size: 12.5)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .panel(cornerRadius: 24)
        }
        .padding(.top, 4)
    }

    /// What the codes go in for, or not — the last one on stays on. The one
    /// group of a round is named by its show's day.
    private func chip(_ group: PassShows.Group, isOnly: Bool) -> some View {
        let isOn = !leftOut.contains(group.id)
        let day = isOnly ? group.show?.shown(on: timeDisplay).dayLine : nil
        return CodeTargetChip(name: day ?? group.name, coverage: isOn ? .every : .none) {
            if !isOn {
                leftOut.remove(group.id)
            } else if chosen.count > 1 {
                leftOut.insert(group.id)
            }
        }
    }
}

/// A photo's codes, as large as they fit with a box round each, so one can be
/// read against the list (``CodePicture/focus(aspect:)``).
private struct CodePicturePanel: View {
    let picture: CodePicture

    private static let height: CGFloat = 230
    /// The design's marker yellow, the same over any photo in either
    /// appearance.
    private static let marker = Color(red: 1, green: 0.84, blue: 0.04)

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let part = picture.focus(aspect: size.width / max(size.height, 1))
            let whole = CGSize(width: size.width / part.width, height: size.height / part.height)
            Image(decorative: picture.image, scale: 1)
                .resizable()
                .overlay { boxes(in: whole) }
                .frame(width: whole.width, height: whole.height)
                .offset(x: -part.minX * whole.width, y: -part.minY * whole.height)
        }
        .frame(height: Self.height)
        // Drawn past the panel's edges, which cut what is seen of it and not
        // what it is touched on: it lay over the photos above, and took every
        // tap meant for them.
        .allowsHitTesting(false)
        .background(Color(red: 0.227, green: 0.227, blue: 0.235))
        .clipShape(.rect(cornerRadius: 20, style: .continuous))
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Text("^[\(picture.boxes.count) code](inflect: true) found"))
    }

    private func boxes(in size: CGSize) -> some View {
        let path = Path { path in
            for box in picture.boxes {
                let place = SlipPlace(corners: box.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) })
                // A little farther out, so the line clears the letters.
                path.addLines(place.widened(across: 6, down: 3).corners)
                path.closeSubpath()
            }
        }
        return ZStack {
            path.fill(Self.marker.opacity(0.16))
            path.stroke(Self.marker, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
    }
}

#Preview {
    Color.clear.sheet(isPresented: .constant(true)) {
        AddCodesView(source: CodeSource(.text("""
        A3F9-K27Q-PX4M
        H8WD-2LZR-6C9T
        T6PL-5NVF-0XQE
        """)), to: LotteryEntry(), of: PreviewData.events[0]) { _ in }
            .library(EventStore.preview)
    }
}
