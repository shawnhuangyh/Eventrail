import SwiftUI

/// One to-do on a sheet of its own: the event, how long is left and what is
/// to be paid, with the way the ticket has come and has still to go on one
/// line; then, a row each, the round, where it is paid and its deadlines, with
/// how far ahead the notification of each comes — as Settings says, and
/// stopped once its step is reached. The button in the bar at its foot marks
/// the step waited on; a pill over it takes that back.
///
/// **Written as answered**: there is no copy here to throw away. A step itself
/// is changed, or the one not written yet added, on ``TicketDeadlineView``,
/// which holds one.
struct TicketTodoSheet: View {
    @Environment(EventStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue

    /// Which to-do, read as it stands with every drawing.
    let link: TicketTodoLink
    /// Whether it stands over its own event's sheet, which it then has no need
    /// to open.
    let isOverEvent: Bool

    @State private var undo: TicketTodoUndo?
    /// The step just deleted on its own page, for as long as it can be put
    /// back. One pill at a time, with ``undo``.
    @State private var removal: RemovalUndo?
    @State private var openEvent: Event?
    @State private var editing: StageEdit?
    @State private var isConfirmingGiveUp = false

    /// The step open on ``TicketDeadlineView``, and whether it is being
    /// written for the first time — as it was when it was tapped, so a step
    /// deleted there does not turn into a new one as the form goes.
    private struct StageEdit: Identifiable {
        let stage: TicketStage
        let isNew: Bool

        var id: TicketStage { stage }
    }

    init(todo link: TicketTodoLink, isOverEvent: Bool = false) {
        self.link = link
        self.isOverEvent = isOverEvent
    }

    private var todo: TicketTodo? {
        let event = store.event(id: link.event.id) ?? link.event
        return TicketTodoList.todos(for: event, tracking: store.tracking(for: event)).first { $0.id == link.id }
    }

    var body: some View {
        let todo = todo
        NavigationStack {
            Group {
                if let todo {
                    page(todo)
                } else {
                    // Its steps were taken off the round meanwhile, or it
                    // is no longer won.
                    ContentUnavailableView("No Longer a To-Do", systemImage: "checklist")
                        .undoPill($removal)
                }
            }
            .navigationTitle(todo.map { Text(TicketTodoText.name(of: $0.kind)) } ?? Text(TicketsView.title))
            .navigationBarTitleDisplayMode(.inline)
            .padNavigationBarOnMac()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                        .tint(.primary)
                        // Given up while a sheet of its own stands over it.
                        .keyboardShortcut(editing == nil && openEvent == nil ? .cancelAction : nil)
                }
                if let todo {
                    ToolbarItem(placement: .primaryAction) { menu(todo) }
                }
            }
        }
        .opensFromOutside()
        .refreshNoticesInSheet()
        .eventSheet($openEvent)
        .sheet(item: $editing) { step in
            if let todo {
                Group {
                    if step.isNew {
                        TicketDeadlineView(event: todo.event, entry: todo.entry, adding: step.stage)
                    } else {
                        TicketDeadlineView(event: todo.event, entry: todo.entry, editing: step.stage) { gone in
                            withAnimation(.snappy) {
                                undo = nil
                                removal = gone
                            }
                        }
                    }
                }
                .macSheetSize(.form)
            }
        }
    }

    private func page(_ todo: TicketTodo) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(todo)
                // The hours move without anyone touching the sheet.
                TimelineView(.everyMinute) { context in
                    status(todo, at: context.date)
                }
                FormCard { rows(todo) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .washBackground()
        .safeAreaInset(edge: .bottom) { foot(todo) }
    }

    // MARK: - The event, and how long is left

    @ViewBuilder
    private func header(_ todo: TicketTodo) -> some View {
        if isOverEvent {
            headerLabel(todo)
        } else {
            Button {
                openEvent = todo.event
            } label: {
                headerLabel(todo)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Opens the event"))
        }
    }

    private func headerLabel(_ todo: TicketTodo) -> some View {
        HStack(spacing: 13) {
            FlyerThumbnail(event: todo.event, width: 50, cornerRadius: 11)
            VStack(alignment: .leading, spacing: 4) {
                Text(todo.event.title)
                    .scalingFont(size: 17, weight: .bold)
                    .multilineTextAlignment(.leading)
                    .titleLines(3)
                HStack(spacing: 3) {
                    Text(verbatim: "\(todo.event.shown(on: timeDisplay).dayLine) · \(todo.event.venue)")
                        .lineLimit(1)
                    if !isOverEvent {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                    }
                }
                .scalingFont(size: 13, weight: .medium)
                .foregroundStyle(isOverEvent ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.brandTint))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .contentShape(.rect)
    }

    /// How long is left beside what is owed, both large, then the day it falls
    /// on and the way the ticket has come.
    private func status(_ todo: TicketTodo, at now: Date) -> some View {
        let zone = timeDisplay == .local ? TimeZone.current : todo.event.timeZone
        // When it was reached, alone: the line over it says what was.
        let reached = todo.isDone ? todo.finished : todo.state == .paid ? todo.payment?.done : nil
        let (caption, left) = reached.map {
            (TicketTodoText.name(of: todo.state),
             Text(verbatim: $0.formatted(.gregorian(in: zone).month(.abbreviated).day())))
        } ?? TicketTodoText.countdown(of: todo, at: now)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                figure(caption, left, alignment: .leading)
                    .foregroundStyle(todo.isUrgent(at: now) ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let total = todo.total {
                    figure(Text("Amount"), Text(verbatim: total.formatted), under: madeUp(todo), alignment: .trailing)
                        .layoutPriority(1)
                }
            }
            if let current = todo.current {
                let when = TicketTodoText.when(current, of: todo, on: timeDisplay)
                let line = todo.state == .paid ? Text("Next: \(when)") : when
                // Said only where it could be taken for the reader's own.
                (zone.identifier == TimeZone.current.identifier ? line : Text("\(line) · \(Text("Venue Time"))"))
                    .scalingFont(size: 13.5)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            way(todo)
        }
        .padding(18)
        .panel(cornerRadius: 24)
    }

    private func figure(_ caption: Text, _ value: Text, under: Text? = nil, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            caption
                .scalingFont(size: 13)
                .foregroundStyle(Color.secondary)
            value
                .scalingFont(size: 25, weight: .bold)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let under {
                under
                    .scalingFont(size: 12.5)
                    .monospacedDigit()
                    .foregroundStyle(Color.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// How the sum is made up, where it was worked out: "¥8,800 × 2".
    private func madeUp(_ todo: TicketTodo) -> Text? {
        guard todo.payment?.owed == nil, let cost = todo.cost, let quantity = todo.entry.wonChoice?.quantity,
              quantity > 1 else { return nil }
        return Text("\(cost.formatted) × \(quantity)")
    }

    // MARK: - The way it has come

    /// Applied, won, paid and picked up, on one line: what is behind in the
    /// ink of the words, what is waited on in the to-do's colour.
    private func way(_ todo: TicketTodo) -> some View {
        var steps: [(name: Text, status: TicketTodo.Step.Status)] = todo.entry.isFirstCome
            ? [(Text("Bought"), .done)] : [(Text("Applied"), .done), (Text("Won"), .done)]
        if todo.state == .notPaid {
            steps.append((TicketTodoText.name(of: .notPaid), .done))
        } else {
            for (stage, kind) in [(TicketStage.payment, TicketTodo.Kind.pay), (.pickup, .pickUp)]
            where todo.entry[stage] != nil {
                let isDone = todo.entry[stage]?.done != nil
                steps.append((isDone ? TicketTodoText.name(of: stage == .payment ? .paid : .issued)
                                     : Text(TicketTodoText.chip(kind)),
                              isDone ? .done : todo.current == stage ? .now : .ahead))
            }
        }
        return HStack(spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                if index > 0 {
                    Rectangle()
                        .fill(step.status == .ahead ? Color(.systemGray4) : Color.secondary)
                        .frame(minWidth: 8, maxWidth: .infinity)
                        .frame(height: 1)
                }
                step.name
                    .fontWeight(step.status == .now ? .bold : .regular)
                    .foregroundStyle(step.status == .now ? AnyShapeStyle(TicketTodoText.tint(of: todo.kind))
                                     : step.status == .done ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
            }
        }
        .scalingFont(size: 13)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Progress"))
    }

    // MARK: - What there is to know of it

    @ViewBuilder
    private func rows(_ todo: TicketTodo) -> some View {
        TicketForm.field("Round") {
            (todo.entry.wonChoice.map { Text("\(LotteryText.round(of: todo.entry)) · \(LotteryText.won($0))") }
                ?? LotteryText.round(of: todo.entry))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
        if let place = todo.place {
            TicketForm.field(todo.kind == .pickUp && todo.payment == nil ? "Pick Up At" : "Pay At") {
                Text(verbatim: place)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
            .accessibilityElement(children: .combine)
        }
        if let link = todo.link {
            Link(destination: link) {
                TicketForm.field {
                    Text("Open \(link.host() ?? link.absoluteString)")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.up.right")
                        .scalingFont(size: 11, weight: .semibold)
                }
                .foregroundStyle(Color.brandTint)
                .contentShape(.rect)
            }
            .accessibilityHint(Text("Opens in your browser"))
        }
        ForEach(todo.stages, id: \.self) { stageRow($0, of: todo) }
        // The other of the two, where it was never written.
        if todo.state != .notPaid, todo.event.isUpcoming {
            ForEach(TicketStage.allCases.filter { todo.entry[$0] == nil }) { addRow($0) }
        }
        if todo.state == .awaitingPayment { giveUpRow(todo) }
    }

    /// The last of the rows rather than a button by the one that says it was
    /// paid, and asked about first.
    private func giveUpRow(_ todo: TicketTodo) -> some View {
        Button { isConfirmingGiveUp = true } label: {
            Text("Didn’t Pay in Time…")
                .scalingFont(size: 16)
                .foregroundStyle(Color.brandTint)
                .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Asked from the button, so the dialog points at it.
        .confirmationDialog("Mark this ticket as not paid?", isPresented: $isConfirmingGiveUp,
                            titleVisibility: .visible) {
            Button("Mark as Not Paid", role: .destructive) {
                withAnimation(.snappy) { marked(store.giveUp(todo)) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its reminders stop and it moves to Done. The lottery round stays as you recorded it.")
        }
    }

    /// One step: its name with how far ahead its notification comes, as
    /// Settings says — or, once it is reached, that it was stopped — and when
    /// it falls. It opens to be changed.
    private func stageRow(_ stage: TicketStage, of todo: TicketTodo) -> some View {
        let isStopped = todo.entry[stage]?.done != nil
        let lead = TicketTodoText.lead(of: stage)
        return Button {
            editing = StageEdit(stage: stage, isNew: false)
        } label: {
            TicketForm.field {
                VStack(alignment: .leading, spacing: 2) {
                    TicketDeadlineView.title(of: stage)
                    // How far ahead it is said, which is not the deadline:
                    // apart from it, under the name.
                    Group {
                        if isStopped {
                            Text("Stopped · \(stoppedBy(stage, of: todo))")
                        } else if let lead {
                            Text("\(Text("Reminder")) · \(ReminderLead.label(of: lead))")
                        } else {
                            Text("No Alert")
                        }
                    }
                    .scalingFont(size: 12.5)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: TicketTodoText.moment(stage, of: todo, on: timeDisplay))
                    .scalingFont(size: 14.5)
                    .monospacedDigit()
                    .strikethrough(isStopped)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                RowChevron()
            }
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Edits this deadline"))
    }

    /// A step not written yet: when it falls, still to be said.
    private func addRow(_ stage: TicketStage) -> some View {
        Button {
            editing = StageEdit(stage: stage, isNew: true)
        } label: {
            TicketForm.field {
                TicketDeadlineView.title(of: stage)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Add")
                    .foregroundStyle(Color.brandTint)
                RowChevron()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// What reached the step a stopped notification stood for.
    private func stoppedBy(_ stage: TicketStage, of todo: TicketTodo) -> Text {
        if todo.entry[stage]?.missed == true { return TicketTodoText.name(of: .notPaid) }
        return TicketTodoText.name(of: stage == .payment ? .paid : .issued)
    }

    // MARK: - The foot

    /// The pill that takes the last mark back, or puts back the step just
    /// deleted, over a bar with the button for the next one.
    private func foot(_ todo: TicketTodo) -> some View {
        VStack(spacing: 10) {
            if let undo {
                TicketTodoUndoPill(undo: undo) { self.undo = nil }
            } else if let removal {
                RemovalUndoPill(removal: removal) { self.removal = nil }
            }
            Group {
                if let action = TicketTodoText.action(of: todo) {
                    Button {
                        withAnimation(.snappy) { marked(store.advance(todo)) }
                    } label: {
                        footLabel(action, isLeading: todo.state != .paid)
                    }
                } else {
                    Button {
                        withAnimation(.snappy) {
                            undo = nil
                            store.stepBack(todo)
                        }
                    } label: {
                        footLabel(Text("Back a Step"), isLeading: false)
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
            // Solid, so nothing of the page is read through the button.
            .background {
                Color(.secondarySystemGroupedBackground)
                    .overlay(alignment: .top) { Divider() }
                    .ignoresSafeArea(edges: .bottom)
            }
        }
    }

    private func footLabel(_ title: Text, isLeading: Bool) -> some View {
        title
            .font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .foregroundStyle(isLeading ? Color.white : Color.brandTint)
            .background(isLeading ? Color.solidTint : Color.brandTint.opacity(0.12), in: .capsule)
            .contentShape(.capsule)
    }

    /// Stands the pill for a mark just made, where one was.
    private func marked(_ mark: TicketTodoUndo?) {
        guard let mark else { return }
        removal = nil
        undo = mark
    }

    private func menu(_ todo: TicketTodo) -> some View {
        Menu {
            if let stage = todo.current ?? todo.stages.last {
                Button("Edit Deadline", systemImage: "square.and.pencil") {
                    editing = StageEdit(stage: stage, isNew: false)
                }
            }
            if !isOverEvent {
                Button("Open Event", systemImage: "calendar") { openEvent = todo.event }
            }
            if todo.stages.contains(where: { todo.entry[$0]?.done != nil }), !todo.isDone {
                Button("Back a Step", systemImage: "arrow.uturn.backward") {
                    withAnimation(.snappy) {
                        undo = nil
                        store.stepBack(todo)
                    }
                }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .menuOrder(.fixed)
    }
}
