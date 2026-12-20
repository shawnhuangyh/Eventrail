import SwiftUI

/// The weather forecast for the event's day at its hall, under its hours on
/// its sheet: the day as a whole, then the doors, the start and the end.
///
/// Drawn only once there is a forecast to draw. ``EventWeather`` does the
/// asking, from the sheet.
struct EventWeatherCard: View {
    let forecast: DayForecast
    let stops: [DayForecast.Stop]

    /// Nil where the forecast has nothing to say of the day or of its hours.
    init?(_ forecast: DayForecast, for event: Event) {
        let stops = forecast.stops(of: event)
        guard forecast.day != nil || !stops.isEmpty else { return nil }
        self.forecast = forecast
        self.stops = stops
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let day = forecast.day { summary(of: day) }
            if !stops.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(stops) { stop in
                        column(stop)
                    }
                }
            }
            credit
        }
        .padding(18)
        .panel(cornerRadius: 28)
        .padding(.horizontal, 18)
    }

    private func summary(of day: DayForecast.Day) -> some View {
        HStack(spacing: 13) {
            symbol(day.symbol, size: 26)
                .frame(width: 38)
            VStack(alignment: .leading, spacing: 3) {
                // Worded by WeatherKit, in the app's language.
                Text(verbatim: day.condition)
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

    private func symbol(_ name: String, size: CGFloat) -> some View {
        Image(systemName: name)
            .symbolVariant(.fill)
            .symbolRenderingMode(.hierarchical)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(Color.brandTint)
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
