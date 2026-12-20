import SwiftUI

/// The time beside a day on a ticket form, asked on the hall's clock whatever
/// Settings prints on, with the ✕ that takes it off — or Add Time, since many
/// notices print a day alone.
struct WallClockTimeField: View {
    let day: CalendarDay
    /// Minutes past midnight at the hall; nil where only the day is written.
    @Binding var minute: Int?
    let zone: TimeZone
    /// What Add Time opens on.
    let adding: Int

    var body: some View {
        if let written = minute {
            DatePicker("Time", selection: Binding<Date> {
                day.date(at: written, in: zone)
            } set: { date in
                let parts = Calendar.gregorian(in: zone).dateComponents([.hour, .minute], from: date)
                minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }, displayedComponents: .hourAndMinute)
            .environment(\.timeZone, zone)
            .tint(.brandTint)
            .fixedSize()
            Button {
                minute = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 17))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 34)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Remove Time"))
        } else {
            Button {
                minute = adding
            } label: {
                Text("Add Time")
                    .foregroundStyle(Color.brandTint)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minHeight: 46)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }
}

/// Which clock a time is asked on, said only where it could be taken for the
/// reader's own.
struct VenueTimeNote: View {
    let event: Event

    var body: some View {
        let zone = event.timeZone
        if zone.identifier != TimeZone.current.identifier {
            Text("Venue Time · \(event.offsetLine(in: zone))")
                .scalingFont(size: 12.5, weight: .medium)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

/// A calendar over the row that asked for a day, whatever `leading` puts at
/// its foot — Clear, Today — and a checkmark.
struct DayPickerPopover<Days: View, Leading: View>: View {
    /// Takes the day shown, where a tap on it would not: one already selected
    /// as the calendar opens.
    let done: () -> Void
    @ViewBuilder let calendar: Days
    @ViewBuilder let leading: Leading

    init(done: @escaping () -> Void, @ViewBuilder calendar: () -> Days,
         @ViewBuilder leading: () -> Leading = { EmptyView() }) {
        self.done = done
        self.calendar = calendar()
        self.leading = leading()
    }

    var body: some View {
        VStack(spacing: 0) {
            calendar
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(.brandTint)
            HStack {
                leading
                Spacer()
                Button("Done", systemImage: "checkmark", action: done)
                    .labelStyle(.iconOnly)
                    .fontWeight(.semibold)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
        }
        .padding(12)
        .frame(width: 340)
        .presentationCompactAdaptation(.popover)
    }
}
