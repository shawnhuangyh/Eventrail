import SwiftUI

/// Every notification the app can send, pushed from Settings' Notifications
/// row, so General keeps to what the reader sets once and lives with.
///
/// A card for each thing heard about: the tickets (a results day, a round's
/// deadline, a payment and a pickup), the goods sale at the hall, the
/// reader's own events (a Live Activity ready to start, on an iPhone; an
/// event moved; a day one was gone to in an earlier year), and on all but a Mac the dates of the performers followed.
/// Each switch with how long before to hear under it, where it has one.
///
/// Every row is an icon, a name and a control, as on the screen behind, with a
/// line of what it covers under it: one switch answers for several dates, and
/// its name can't list them. A refusal the reader can mend takes that line's
/// place, with the way to the switch that mends it.
struct NotificationSettingsView: View {
    private let reminders = LotteryReminders.shared
    private let activityReminders = ActivityReminders.shared
    private let eventReminders = EventReminders.shared
    private let newDateAlerts = NewDateAlerts.shared
    private let changeAlerts = ChangeAlerts.shared
    private let onThisDayReminders = OnThisDayReminders.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SettingSection(TicketsView.title) {
                    remindersRow
                    SettingRowDivider()
                    openingAlertRow
                    SettingRowDivider()
                    deadlineAlertRow
                }
                SettingSection("Goods Sale") {
                    eventRemindersRow
                    SettingRowDivider()
                    goodsAlertRow
                }
                SettingSection("My Events") {
                    // An iPhone's alone: an iPad and a Mac show no Live
                    // Activities to be reminded of.
                    if ActivityReminders.isOffered {
                        activityRemindersRow
                        SettingRowDivider()
                    }
                    changeAlertsRow
                    SettingRowDivider()
                    onThisDayRow
                }
                // Not a Mac's, which runs no background refresh.
                if NewDateAlerts.isOffered {
                    SettingSection("Following") {
                        newDateAlertsRow
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .washBackground()
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reminders.refreshAuthorization() }
    }

    /// Whether any switch here is on while the system refuses the app
    /// notifications — said on Settings' Notifications row, so a refusal is
    /// not hidden behind the chevron.
    static var isRefused: Bool {
        guard LotteryReminders.shared.authorization == .denied else { return false }
        return LotteryReminders.shared.isEnabled
            || EventReminders.shared.isEnabled
            || ChangeAlerts.shared.isEnabled
            || OnThisDayReminders.shared.isEnabled
            || (ActivityReminders.isOffered && ActivityReminders.shared.isEnabled)
            || (NewDateAlerts.isOffered && NewDateAlerts.shared.isEnabled)
    }

    private static let notificationSettings = URL(string: UIApplication.openNotificationSettingsURLString)!
    private static let appSettings = URL(string: UIApplication.openSettingsURLString)!

    /// Why a switch that is on sends nothing, and the page its mend is on.
    private struct Refusal {
        let status: Text
        let mend: URL
    }

    /// Notifications off for the whole app, mended on the app's notification
    /// page — the one refusal every switch here can meet.
    private var refusal: Refusal? {
        guard reminders.authorization == .denied else { return nil }
        return Refusal(status: Text("Notifications are off in Settings"), mend: Self.notificationSettings)
    }

    /// One switch and what it covers — or, with the switch on and the system
    /// saying no, the refusal the reader can mend.
    private func alertSwitch(_ symbol: String, _ title: LocalizedStringKey, detail: LocalizedStringKey,
                             isOn: Binding<Bool>, refusal: Refusal?) -> some View {
        let refusal = isOn.wrappedValue ? refusal : nil
        return Toggle(isOn: isOn) {
            SettingRowLabel(symbol, title, detail: detail, status: refusal?.status, needsAttention: true) {
                if let refusal {
                    OpenSettingsLink(destination: refusal.mend)
                }
            }
        }
        .settingSwitch()
        .settingRowPadding()
    }

    /// How long before to hear, one answer for everything the switch above it
    /// governs. Chosen from a menu on the value, as Translate Into is, for the
    /// same reason; dimmed while that switch is off.
    private func leadMenu(_ symbol: String, _ title: LocalizedStringKey, detail: LocalizedStringKey? = nil,
                          lead: Binding<Int?>, choices: [Int], isEnabled: Bool) -> some View {
        SettingRowLabel(symbol, title, detail: detail) {
            SettingRowMenu(lead.wrappedValue.map { Text(verbatim: ReminderLead.label(of: $0)) } ?? Text("No Alert")) {
                Picker(title, selection: lead) {
                    Text("No Alert").tag(Int?.none)
                    Divider()
                    ForEach(choices, id: \.self) { lead in
                        Text(verbatim: ReminderLead.label(of: lead)).tag(Int?.some(lead))
                    }
                }
                // The choices in the menu itself, as Translate Into's are.
                .pickerStyle(.inline)
            }
        }
        .settingRowPadding()
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .sensoryFeedback(.selection, trigger: lead.wrappedValue)
    }

    // MARK: - Tickets

    /// On until the reader turns it off — see ``LotteryReminders``. The
    /// system's prompt comes as a results day is written down; turned back on
    /// here with nothing asked yet, the switch asks, as every switch here
    /// does.
    private var remindersRow: some View {
        @Bindable var reminders = reminders
        return alertSwitch("bell", "Lottery and Payment Reminders",
                           detail: "Sales opening, deadlines, results, payment and pickup",
                           isOn: $reminders.isEnabled, refusal: refusal)
    }

    /// How long before a lottery round's application deadline, or a won
    /// round's payment deadline, its notification comes
    /// (``LotteryReminders/deadlineLead``).
    private var deadlineAlertRow: some View {
        @Bindable var reminders = reminders
        return leadMenu("hourglass", "Before a Deadline", detail: "To apply, and to pay", lead: $reminders.deadlineLead,
                        choices: LotteryReminders.deadlineLeads, isEnabled: reminders.isEnabled)
    }

    /// How long before a round starts taking applications, or a first-come
    /// round goes on sale, its notification comes
    /// (``LotteryReminders/openingLead``).
    private var openingAlertRow: some View {
        @Bindable var reminders = reminders
        return leadMenu("alarm", "Before a Sale Opens", lead: $reminders.openingLead,
                        choices: LotteryReminders.openingLeads, isEnabled: reminders.isEnabled)
    }

    // MARK: - Goods sale

    /// On until the reader turns it off — see ``EventReminders``: the times
    /// of the goods sale at the hall.
    private var eventRemindersRow: some View {
        @Bindable var eventReminders = eventReminders
        return alertSwitch("bag", "Goods Sale Reminders", detail: "The goods sale times you write for an event",
                           isOn: $eventReminders.isEnabled, refusal: refusal)
    }

    /// How long before a time of the goods sale its notification comes
    /// (``EventReminders/goodsLead``).
    private var goodsAlertRow: some View {
        @Bindable var eventReminders = eventReminders
        return leadMenu("alarm", "Goods Sale Alert", lead: $eventReminders.goodsLead,
                        choices: EventReminders.goodsLeads, isEnabled: eventReminders.isEnabled)
    }

    // MARK: - My events

    /// On until the reader turns it off — see ``ActivityReminders``. Refused
    /// too where Live Activities are off, on the app's own page, where their
    /// switch is.
    private var activityRemindersRow: some View {
        @Bindable var activityReminders = activityReminders
        let activitiesOff = EventActivities.shared.isEnabled
            ? nil : Refusal(status: Text("Live Activities are off in Settings"), mend: Self.appSettings)
        return alertSwitch(EventActivities.symbol, "Live Activity Reminders",
                           detail: "On the day, for events you hold a ticket for",
                           isOn: $activityReminders.isEnabled, refusal: refusal ?? activitiesOff)
    }

    /// On until the reader turns it off — see ``ChangeAlerts``.
    private var changeAlertsRow: some View {
        @Bindable var changeAlerts = changeAlerts
        return alertSwitch("calendar.badge.exclamationmark", "Change Alerts",
                           detail: "When one of your events changes its date, time or venue",
                           isOn: $changeAlerts.isEnabled, refusal: refusal)
    }

    /// On until the reader turns it off — see ``OnThisDayReminders``.
    private var onThisDayRow: some View {
        @Bindable var onThisDayReminders = onThisDayReminders
        return alertSwitch("memories", "On This Day Reminders",
                           detail: "On a day you went to an event in an earlier year",
                           isOn: $onThisDayReminders.isEnabled, refusal: refusal)
    }

    // MARK: - Following

    /// Off until the reader turns it on — see ``NewDateAlerts``. Refused too
    /// where Background App Refresh is off, on the app's own page, where its
    /// switch is.
    private var newDateAlertsRow: some View {
        @Bindable var newDateAlerts = newDateAlerts
        let refreshOff = newDateAlerts.backgroundRefresh == .available
            ? nil : Refusal(status: Text("Background App Refresh is off in Settings"), mend: Self.appSettings)
        return alertSwitch("bell.badge", "New Date Alerts",
                           detail: "When a performer you follow announces a new date",
                           isOn: $newDateAlerts.isEnabled, refusal: refusal ?? refreshOff)
    }
}

#Preview {
    NavigationStack {
        NotificationSettingsView()
    }
}
