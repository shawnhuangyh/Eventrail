import SwiftUI

/// The weather forecast for the event's day at its hall, under its hours on
/// its sheet: the day as a whole, then the doors, the start and the end.
///
/// An event still too far off to be forecast keeps the card, which says from
/// when to look; so does one whose forecast could not be had. ``EventWeather``
/// does the asking, from the sheet.
struct EventWeatherCard: View {
    enum Outlook {
        case forecast(DayForecast)
        /// Too far off — see ``DayForecast/opens(for:)``.
        case notYet
        case unavailable
    }

    /// On its hall's clock (``Event/published(in:)``).
    let event: Event
    let outlook: Outlook

    var body: some View {
        Group {
            switch outlook {
            case .forecast(let forecast):
                let stops = forecast.stops(of: event)
                if forecast.day != nil || !stops.isEmpty {
                    details(of: forecast, stops: stops)
                } else {
                    // Days that are not the hall's, and no times published.
                    unavailable
                }
            case .notYet:
                let days = DayForecast.daysUntilOpen(for: event)
                let opens = monthAndDay(DayForecast.opens(for: event))
                notice("No Forecast Yet", Text("Check back in ^[\(days) day](inflect: true) (\(opens))."))
            case .unavailable:
                unavailable
            }
        }
        .padding(18)
        .panel(cornerRadius: 28)
        .padding(.horizontal, 18)
    }

    private var unavailable: some View {
        notice("Weather Not Available", Text("Check back later."))
    }

    private func notice(_ title: LocalizedStringKey, _ detail: Text) -> some View {
        HStack(spacing: 13) {
            symbol("cloud.sun", size: 24, tint: .secondary)
                .frame(width: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .scalingFont(size: 15, weight: .bold)
                detail
                    .scalingFont(size: 13, weight: .medium)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    /// "Dec 24", on the hall's clock.
    private func monthAndDay(_ date: Date) -> String {
        date.formatted(.gregorian(in: event.timeZone).month(.abbreviated).day())
    }

    private func details(of forecast: DayForecast, stops: [DayForecast.Stop]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let day = forecast.day {
                summary(of: day)
            } else {
                Text(verbatim: monthAndDay(event.date))
                    .scalingFont(size: 17, weight: .bold)
            }
            if !stops.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(stops) { stop in
                        column(stop)
                    }
                }
            }
            credit
        }
    }

    private func summary(of day: DayForecast.Day) -> some View {
        HStack(spacing: 13) {
            symbol(day.symbol, size: 26)
                .frame(width: 38)
            VStack(alignment: .leading, spacing: 3) {
                // The day it is for, so it is not taken for today's. The rest
                // worded by WeatherKit, in the app's language.
                Text(verbatim: "\(monthAndDay(event.date)) · \(day.condition)")
                    .scalingFont(size: 17, weight: .bold)
                Text("High \(DayForecast.degrees(day.high)) · Low \(DayForecast.degrees(day.low))")
                    .scalingFont(size: 13, weight: .medium)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            precipitation(day.precipitationChance)
                .scalingFont(size: 13, weight: .semibold)
        }
        .accessibilityElement(children: .combine)
    }

    private func column(_ stop: DayForecast.Stop) -> some View {
        VStack(spacing: 6) {
            Text(Self.label(for: stop.kind))
                .font(.system(size: 10, weight: .semibold))
                .kerning(0.4)
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                symbol(stop.hour.symbol, size: 16)
                    .accessibilityLabel(Text(verbatim: stop.hour.condition))
                Text(verbatim: DayForecast.degrees(stop.hour.temperature))
                    .font(.system(size: 18, weight: .bold))
                    .monospacedDigit()
            }
            precipitation(stop.hour.precipitationChance)
                .font(.system(size: 12, weight: .medium))
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 11)
        .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private static func label(for kind: DayForecast.Stop.Kind) -> LocalizedStringKey {
        switch kind {
        case .doors: "Doors"
        case .start: "Start"
        case .end: "End"
        }
    }

    private func symbol(_ name: String, size: CGFloat, tint: Color = .brandTint) -> some View {
        Image(systemName: name)
            .symbolVariant(.fill)
            .symbolRenderingMode(.hierarchical)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(tint)
    }

    /// An umbrella rather than a drop, since it may be snow.
    private func precipitation(_ chance: Double) -> some View {
        let percent = chance.formatted(.percent.precision(.fractionLength(0)))
        return HStack(spacing: 4) {
            Image(systemName: "umbrella.fill")
                .imageScale(.small)
            Text(verbatim: percent)
                .monospacedDigit()
        }
        .foregroundStyle(.secondary)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(percent) chance of precipitation")
    }

    /// Apple Weather's mark and the link to its sources — both a condition of
    /// showing its forecasts, and the mark written exactly so.
    private var credit: some View {
        HStack(spacing: 6) {
            Text(verbatim: "\u{F8FF} Weather")
                .accessibilityLabel(Text(verbatim: "Apple Weather"))
            Spacer(minLength: 8)
            Link(destination: EventWeather.legalPage) {
                Text("Data Sources")
                    .underline()
                    .widerTapArea()
            }
        }
        .scalingFont(size: 11, weight: .medium)
        .foregroundStyle(.secondary)
    }
}
