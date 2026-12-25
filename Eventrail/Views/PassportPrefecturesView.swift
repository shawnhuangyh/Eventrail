import SwiftUI

/// What the Passport's 47 prefectures are opened by — an item for
/// ``SwiftUI/View/passportDrawer(item:content:)``, with nothing to say but
/// that they are open.
struct PassportPrefecturesOpening: Identifiable {
    let id = UUID()
}

/// All 47 prefectures, area by area as the site groups them (``Region``):
/// those the reader has been to filled in, each with how many events they went
/// to there and the way to them (``AttendedHistoryView``), and the rest faint.
///
/// Behind the count on the Passport's map, in the slice the map was showing. A
/// drawer with a stack of its own for the reason ``PassportMapSheet`` has one:
/// the history a prefecture opens is pushed inside it.
struct PassportPrefecturesSheet: View {
    /// Set beside the Duo's fold, where the drawer is drawn on the Passport's
    /// own stack.
    @Environment(\.closesPassportDrawer) private var closesBesideFold

    /// Those the reader has been to, by name
    /// (``PassportStats/visitedPrefectures``).
    let visited: [String: PassportStats.VisitedPrefecture]
    /// How many halls they have been to that are in none of the 47, as far as
    /// is known (``PassportStats/venuesInNoPrefecture``).
    let venuesElsewhere: Int
    let scope: PassportScope

    var body: some View {
        Group {
            if closesBesideFold != nil {
                page.washBackground()
            } else {
                NavigationStack {
                    page
                        .toolbar(.hidden, for: .navigationBar)
                        .washBackground()
                        .venueDestination()
                        .padNavigationBarOnMac()
                }
            }
        }
        .presentationDetents([.medium, .large])
        .opensFromOutside()
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            PassportSheetHeader(eyebrow: Text("\(visited.count) of 47 prefectures"), title: "Prefectures")
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(Region.allCases) { region in
                        PassportRegionCard(region: region, visited: visited, scope: scope)
                    }
                    if venuesElsewhere > 0 { elsewhere }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    /// Said because a prefecture here can be faint for want of an address, not
    /// of a visit.
    private var elsewhere: some View {
        Text("Not counted: ^[\(venuesElsewhere) venue](inflect: true) abroad or with no address read yet.")
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
    }
}

/// One area: how many of its prefectures the reader has been to, and each.
private struct PassportRegionCard: View {
    @PlaceNaming private var places

    let region: Region
    let visited: [String: PassportStats.VisitedPrefecture]
    let scope: PassportScope

    var body: some View {
        let prefectures = region.prefectures
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                places.name(of: region)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(prefectures.count { visited[$0] != nil }) of \(prefectures.count)")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 7)], spacing: 7) {
                ForEach(prefectures, id: \.self) { prefecture in
                    if let visit = visited[prefecture] {
                        NavigationLink(value: AttendedLink(visit, scope: scope)) {
                            chip(prefecture, count: visit.count)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("\(places.spelling(ofPrefecture: prefecture)), ^[\(visit.count) event](inflect: true)"))
                        .accessibilityHint("Shows the events you went to")
                    } else {
                        chip(prefecture, count: nil)
                            .accessibilityElement(children: .combine)
                            .accessibilityValue("Not visited yet")
                    }
                }
            }
        }
        .padding(14)
        .panel(cornerRadius: 22)
    }

    /// A prefecture's name — on the tint with its events beside it, or faint
    /// where the reader has not been.
    private func chip(_ prefecture: String, count: Int?) -> some View {
        HStack(spacing: 4) {
            places.name(ofPrefecture: prefecture)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            if let count {
                Text(count, format: .number)
                    .font(.system(size: 11, weight: .bold))
                    .monospacedDigit()
                    .opacity(0.8)
            }
        }
        .font(.system(size: 13.5, weight: .semibold))
        // White on the tint, and black on the dark one, as the map's bubbles
        // are.
        .foregroundStyle(count == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color(.systemBackground)))
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(count == nil ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(Color.brandTint)))
        .contentShape(.rect)
    }
}

#Preview {
    PassportPrefecturesSheet(
        visited: [
            "東京都": .init(name: "東京都", venues: ["日本武道館"], count: 42),
            "神奈川県": .init(name: "神奈川県", venues: ["横浜アリーナ"], count: 11),
            "大阪府": .init(name: "大阪府", venues: ["大阪城ホール"], count: 7),
            "北海道": .init(name: "北海道", venues: ["Zepp Sapporo"], count: 1),
        ],
        venuesElsewhere: 2, scope: .allTime)
    .library(EventStore.preview)
}
