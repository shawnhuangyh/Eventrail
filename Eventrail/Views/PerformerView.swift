import SwiftUI

/// How a performer page was reached, and so how much the app already knows
/// about who it is opening.
///
/// The two entry points publish different amounts: the Performers scope of
/// Search hands over the whole profile, while an event's billing prints names
/// and nothing else.
nonisolated enum PerformerLink: Hashable {
    /// From performer search, which carries the actor id and the already-escaped
    /// slug the site addresses their pages by.
    case profile(PerformerProfile)
    /// From an event's billing, or from another performer's same-bill list.
    /// The profile behind the name has to be found first.
    case billed(name: String)

    var name: String {
        switch self {
        case .profile(let profile): profile.name
        case .billed(let name): name
        }
    }
}

/// One performer: who Eventernote says they are, everything they are billed on,
/// and how much of it the reader has been to — read and laid out as a hall's
/// page is (``ListingRead``, ``ListingSections``).
///
/// There is deliberately no picture at the top. Eventernote publishes no
/// portrait of a performer, and the flyer for what they are billed on is the
/// artwork for an event rather than a likeness of them — so the page opens on
/// the name instead of dressing one up as the other.
struct PerformerView: View {
    @Environment(EventStore.self) private var store
    @Environment(RefreshNotices.self) private var notices: RefreshNotices?
    @Environment(\.verticalBarEdge) private var verticalBarEdge

    let link: PerformerLink

    @State private var listing: ListingRead<PerformerProfile>
    @State private var openEvent: Event?
    /// When the page was last refreshed by hand, so the flyers on it are asked
    /// about again with the rows — see ``EnvironmentValues/imagesCheckedSince``.
    @State private var imagesCheckedSince: Date?
    /// Who is in the group this page is, open over it (``PerformerGroupSheet``).
    @State private var editingMembers: MembersOpening?

    init(link: PerformerLink) {
        self.link = link
        _listing = State(initialValue: ListingRead(
            cacheKey: link.cacheKey,
            // A performer found stays found: their page is the listing.
            resolve: { known in
                if let known { return known }
                return try await Self.resolve(link)
            },
            listing: { profile, page in
                try await EventernoteClient.shared.events(forPerformer: profile, page: page)
            }))
    }

    private var profile: PerformerProfile? { listing.subject }

    /// Whose listing this is, for the screens and headings that are shared with
    /// a hall's page.
    private var subject: ListingSubject { .performer(link.name) }

    var body: some View {
        ListingPage(subject: subject, listing: listing, openEvent: $openEvent,
                    imagesCheckedSince: imagesCheckedSince) {
            subtitle
        } found: {
            ListingSections(subject: subject, listing: listing, openEvent: $openEvent) {
                groupCard
            }
        }
        .toolbar { actionBar }
        // The names billed beside the group are read off the library and
        // this page's listing as far as it has been read.
        .sheet(item: $editingMembers) { _ in
            PerformerGroupSheet(group: link.name, events: store.library + listing.feed.items)
                .macSheetSize(.form)
        }
    }

    // MARK: - The group

    /// Who is in the group this page is, or which groups they are in — as
    /// the reader has said (``EventStore/performerGroups``), since
    /// Eventernote never does.
    @ViewBuilder
    private var groupCard: some View {
        let groups = store.performerGroups
        if let group = groups.group(named: link.name) {
            PerformerGroupCard(title: "Members", names: group.members) {
                editingMembers = MembersOpening()
            }
        } else if !groups.groups(of: link.name).isEmpty {
            PerformerGroupCard(title: "Groups", names: groups.groups(of: link.name), edit: nil)
        }
    }

    /// The members sheet opened — a value of its own for `sheet(item:)`.
    private struct MembersOpening: Identifiable {
        let id = UUID()
    }

    /// Turns whatever the page was opened with into a profile: nil where the
    /// site lists nobody under exactly the billed name.
    nonisolated private static func resolve(_ link: PerformerLink) async throws -> PerformerProfile? {
        switch link {
        case .profile(let profile): profile
        case .billed(let name): try await EventernoteClient.shared.performer(named: name)
        }
    }

    // MARK: - Who they are

    @ViewBuilder
    private var subtitle: some View {
        switch listing.lookup {
        case .looking:
            Text("Looking this performer up on Eventernote…")
        case .unlisted, .failed:
            // What went wrong is said under the header, where it can be acted on.
            EmptyView()
        case .found(let profile):
            HStack(spacing: 7) {
                if let reading = profile.reading {
                    Text(verbatim: reading)
                }
                if profile.reading != nil, profile.fanCount != nil {
                    Circle()
                        .fill(.tertiary)
                        .frame(width: 3, height: 3)
                }
                if let fans = profile.fanCount {
                    // The site's count of the people who favourited them, which
                    // is not a count of their events.
                    Text("^[\(fans) fan](inflect: true) on Eventernote")
                        .monospacedDigit()
                }
            }
        }
    }

    // MARK: - Actions

    /// What the reader can do with the performer, in a bar along the bottom
    /// of the page as an event's sheet has one: follow them, star them once
    /// followed, share the page, and — in a ⋯ menu, as on the sheet — open it
    /// on Eventernote or read it again. One capsule at the leading edge, with the space beside it left
    /// empty for the page to show through.
    ///
    /// Only once the page behind the name is found: a name the site files
    /// nobody under has nothing to follow, share or open.
    @ToolbarContentBuilder
    private var actionBar: some ToolbarContent {
        if let profile {
            let isFollowing = store.isFollowing(profile)
            ToolbarItemGroup(placement: .bottomBar) {
                // In words, as an event's bar keeps it. Following again is the
                // same button, so letting them go asks nothing.
                BarMembership(isMember: isFollowing, isWorded: verticalBarEdge == nil,
                              joined: Text("performer.followed",
                                           comment: "On a performer's bar, over a menu: the reader follows them."),
                              join: "Follow") {
                    withAnimation(.snappy) { store.toggleFollow(profile) }
                } menu: {
                    Button("Unfollow", systemImage: "person.badge.minus", role: .destructive) {
                        withAnimation(.snappy) { store.toggleFollow(profile) }
                    }
                }

                if isFollowing {
                    StarButton(performer: profile)
                        .tint(store.isStarred(profile) ? .starred : .brandTint)
                }

                ShareLink(item: profile.pageURL)
                    .tint(.brandTint)

                // Everything in the bar as well, as the sheet's menu has it, so
                // the menu is the whole of what can be done here — in the
                // sheet's groups: the reader's own, passing it on, and the
                // page it was read from.
                EventernotePageMenu(page: profile.pageURL, isRefreshing: listing.isRefreshing) {
                    imagesCheckedSince = .now
                    Task { await listing.refresh(byHand: true, store: store, notices: notices) }
                } items: {
                    Button {
                        withAnimation(.snappy) { store.toggleFollow(profile) }
                    } label: {
                        Label(isFollowing ? "Unfollow" : "Follow",
                              systemImage: isFollowing ? "person.badge.minus" : "plus")
                    }

                    if isFollowing { StarButton(performer: profile) }

                    Button("Group Members", systemImage: "person.3") {
                        editingMembers = MembersOpening()
                    }

                    Divider()

                    ShareLink(item: profile.pageURL) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }

                    Divider()
                }
                .tint(.brandTint)
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
        }
    }
}

#Preview {
    NavigationStack {
        PerformerView(
            link: .profile(
                PerformerProfile(id: 2890, name: "水瀬いのり", reading: "みなせいのり",
                                 fanCount: 5514, slug: "%E6%B0%B4%E7%80%AC%E3%81%84%E3%81%AE%E3%82%8A")
            )
        )
    }
    .library(EventStore.preview)
}

/// The names a performer's group holds, or the groups a performer is in, on
/// their page: each opening their own page, with Edit where it is the group's
/// own list.
struct PerformerGroupCard: View {
    let title: LocalizedStringKey
    let names: [String]
    let edit: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: title, count: names.count) {
                if let edit {
                    Button(action: edit) {
                        Text("Edit")
                            .widerTapArea()
                    }
                    .scalingFont(size: 14, weight: .semibold)
                    .foregroundStyle(Color.brandTint)
                    .buttonStyle(.plain)
                }
            }

            VStack(spacing: 3) {
                ForEach(names, id: \.self) { name in
                    NavigationLink(value: PerformerLink.billed(name: name)) {
                        HStack(spacing: 12) {
                            Text(verbatim: name)
                                .scalingFont(size: 14, weight: .semibold)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            RowChevron()
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 8)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(17)
        .panel(cornerRadius: 28)
        .padding(.horizontal, 18)
    }
}
