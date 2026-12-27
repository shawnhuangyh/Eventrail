import SwiftUI

/// What the reader's own record has up over an event's sheet, opened from its
/// Ticket card (``EventTicketCard``), its Lotteries card
/// (``EventLotteriesCard``) or its note. One at a time, and each written down
/// by itself: a round is not answered inside the ticket it may come to.
enum EventRecordSheet: Identifiable {
    /// A round's own page, by the round or a draw of it.
    case round(LotteryEntry)
    /// The page of a new one: a lottery applied for, or a ticket bought.
    case adding(LotteryEntryView.Offer)
    /// The seat and the price of the ticket held.
    case details
    /// What a win still asks: its payment and its pickup.
    case todo(TicketTodoLink)
    /// The first of those, for a win with neither written.
    case deadline(LotteryEntry)
    case note

    var id: String {
        switch self {
        case .round(let entry): "round/\(entry.id)"
        case .adding(let offer): "adding/\(offer)"
        case .details: "details"
        case .todo(let link): "todo/\(link.id)"
        case .deadline(let entry): "deadline/\(entry.id)"
        case .note: "note"
        }
    }
}

/// The sheet `sheet` names, over the sheet of `event`.
struct EventRecordPage: View {
    @Environment(EventStore.self) private var store
    let sheet: EventRecordSheet
    let event: Event

    var body: some View {
        let tracking = store.tracking(for: event)
        Group {
            switch sheet {
            case .round(let entry): LotteryEntryView(event: event, tracking: tracking, entry: entry)
            case .adding(let offer): LotteryEntryView(event: event, tracking: tracking, adding: offer)
            case .details: TicketDetailsView(event: event, tracking: tracking)
            case .todo(let link): TicketTodoSheet(todo: link, isOverEvent: true)
            case .deadline(let entry): TicketDeadlineView(event: event, entry: entry, adding: .payment)
            case .note: EventNoteView(event: event, note: tracking.note)
            }
        }
        .macSheetSize(.form)
    }
}
