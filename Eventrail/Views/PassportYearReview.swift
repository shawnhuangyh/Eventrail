import SwiftUI

/// The way to a year of the Passport as one picture, at the head of the page
/// while that year is the one being read
/// (``PassportStats/reviewYear(in:of:)``).
struct PassportReviewRow: View {
    let year: Int
    /// Opens the picture (``PassportShareSheet``).
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.brandTint)
                    .frame(width: 36, height: 36)
                    .background(Color.brandTint.opacity(0.15), in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Year in Review")
                        .font(.system(size: 15.5, weight: .bold))
                    // The year as a name rather than a quantity, for the
                    // reason its chip gives (``PassportScope/chipLabel``).
                    Text("Your \(String(year)) as one picture, to save or share")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.brandTint)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .panel(cornerRadius: 28)
    }
}

/// What heads the year's picture: the year, as large as the picture allows.
struct PassportReviewHeading: View {
    let year: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: String(year))
                .font(.system(size: 84, weight: .heavy))
                .kerning(-4)
                .monospacedDigit()
                .foregroundStyle(Color.brandTint)
                .lineLimit(1)
                // A figure this size stands in from its own edge; back out
                // over the words under it.
                .padding(.leading, -4)
            Text("Year in Review")
                .font(.system(size: 22, weight: .bold))
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The events a year opened and closed on — one alone where the reader went
/// to one. The year still running has no last event yet, so its newest is
/// called the latest.
struct PassportReviewEndsCard: View {
    let stats: PassportStats
    let isOver: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let first = stats.events.last {
                end("First Event", first)
            }
            if stats.events.count > 1, let last = stats.events.first {
                end(isOver ? "Last Event" : "Latest Event", last)
                    .padding(.top, 14)
                    .overlay(alignment: .top) { Divider() }
            }
        }
        .padding(16)
        .panel(cornerRadius: 28)
    }

    private func end(_ title: LocalizedStringKey, _ event: Event) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title)
                .font(.system(size: 15.5, weight: .bold))
            PassportReviewEventRow(event: event)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One event in the year's picture. Its title is given two lines, where the
/// Passport's own rows cut it at one: a picture has no page to open for the
/// rest.
private struct PassportReviewEventRow: View {
    /// Which clock the day is printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue
    let event: Event

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: event.title)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(2)
            Text(verbatim: "\(event.shown(on: timeDisplay).dayLine) · \(event.venue)")
                .font(.system(size: 11.5))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
