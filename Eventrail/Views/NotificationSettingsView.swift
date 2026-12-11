import SwiftUI

/// Every notification the app can send, pushed from Settings' Notifications
/// row, so General keeps to what the reader sets once and lives with.
///
/// A card for each thing heard about: the tickets (a results day, a round's
/// deadline, a payment and a pickup), the goods sale at the hall, the
/// reader's own events (a Live Activity ready to start, on an iPhone; an
/// event moved), and on all but a Mac the dates of the performers followed.
/// Each switch with how long before to hear under it, where it has one.
///
/// Every row is an icon, a name and a control, as on the screen behind; one
/// speaks up underneath only for a refusal the reader can mend, with the way
/// to the switch that mends it.
struct NotificationSettingsView: View {
    private let reminders = LotteryReminders.shared
    private let activityReminders = ActivityReminders.shared
    private let eventReminders = EventReminders.shared
    private let newDateAlerts = NewDateAlerts.shared
    private let changeAlerts = ChangeAlerts.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                section(TicketsView.title) {
                    remindersRow
                    SettingRowDivider()
                    openingAlertRow
                    SettingRowDivider()
                    deadlineAlertRow
                }
                section("Goods Sale") {
                    eventRemindersRow
                    SettingRowDivider()
                    goodsAlertRow
                }
                section("My Events") {
                    // An iPhone's alone: an iPad and a Mac show no Live
                    // Activities to be reminded of.
                    if ActivityReminders.isOffered {
                        activityRemindersRow
                        SettingRowDivider()
                    }
                    changeAlertsRow
                }
                // Not a Mac's, which runs no background refresh.
                if NewDateAlerts.isOffered {
                    section("Following") {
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

    /// A heading and the one card under it, as Settings draws its own.
    private func section<Rows: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder rows: () -> Rows
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(label: title)
                .padding(.top, 14)
            VStack(spacing: 0, content: rows)
                .panel()
        }
    }

    /// Whether any switch here is on while the system refuses the app
    /// notifications — said on Settings' Notifications row, so a refusal is
    /// not hidden behind the chevron.
    static var isRefused: Bool {
        guard LotteryReminders.shared.authorization == .denied else { return false }
        return LotteryReminders.shared.isEnabled
            || EventReminders.shared.isEnabled
            || ChangeAlerts.shared.isEnabled
            || (ActivityReminders.isOffered && ActivityReminders.shared.isEnabled)
            || (NewDateAlerts.isOffered && NewDateAlerts.shared.isEnabled)
    }

    private static let notificationSettings = URL(string: UIApplication.openNotificationSettingsURLString)!
    private static let appSettings = URL(string: UIApplication.openSettingsURLString)!

    /// The way to the system's switch, under a row's refusal.
    private func openSettings(_ destination: URL) -> some View {
        Link("Open Settings", destination: destination)
            .scalingFont(size: 12.5, weight: .semibold)
            .foregroundStyle(Color.brandTint)
            .buttonStyle(.plain)
    }

    // MARK: - Tickets

    /// On until the reader turns it off — see ``LotteryReminders``. The
    /// system's prompt comes as a results day is written down; turned back on
    /// here with nothing asked yet, the switch asks.
    private var remindersRow: some View {
        @Bindable var reminders = reminders
        return Toggle(isOn: $reminders.isEnabled) {
            SettingRowLabel("bell", "Lottery Reminders",
                            status: remindersStatus, needsAttention: true) {
                if remindersStatus != nil {
                    openSettings(Self.notificationSettings)
                }
            }
        }
        .settingSwitch()
        .settingRowPadding()
    }

    /// Only a refusal the reader can mend: the switch on and the system
    /// saying no.
    private var remindersStatus: Text? {
        guard reminders.isEnabled, reminders.authorization == .denied else { return nil }
        return Text("Notifications are off in Settings")
    }

    /// How long before a lottery round's application deadline, or a won
    /// round's payment deadline, its notification comes — one answer for
    /// every round, rather than one asked on each
    /// (``LotteryReminders/deadlineLead``). Chosen from a menu
    /// on the value, as Translate Into is, for the same reason; dimmed while
    /// the switch above it, which governs it, is off.
    private var deadlineAlertRow: some View {
        @Bindable var reminders = reminders
        return SettingRowLabel("hourglass", "Deadline Alert") {
            Menu {
                Picker("Deadline Alert", selection: $reminders.deadlineLead) {
                    Text("No Alert").tag(Int?.none)
                    Divider()
                    ForEach(LotteryReminders.deadlineLeads, id: \.self) { lead in
                        Text(verbatim: ReminderLead.label(of: lead)).tag(Int?.some(lead))
                    }
                }
                // The choices in the menu itself, as Translate Into's are.
                .pickerStyle(.inline)
            } label: {
                SettingRowValue(deadlineLeadName, accessory: "chevron.up.chevron.down")
                    .fixedSize()
            }
            .buttonStyle(.plain)
        }
        .settingRowPadding()
        .disabled(!reminders.isEnabled)
        .opacity(reminders.isEnabled ? 1 : 0.4)
        .sensoryFeedback(.selection, trigger: reminders.deadlineLead)
    }

    private var deadlineLeadName: Text {
        reminders.deadlineLead.map { Text(verbatim: ReminderLead.label(of: $0)) } ?? Text("No Alert")
    }

    /// How long before a round starts taking applications, or a first-come
    /// round goes on sale, its notification comes — one answer for every
    /// round (``LotteryReminders/openingLead``), chosen as Deadline Alert is
    /// and dimmed with it.
    private var openingAlertRow: some View {
        @Bindable var reminders = reminders
        return SettingRowLabel("alarm", "Sale Opening Alert") {
            Menu {
                Picker("Sale Opening Alert", selection: $reminders.openingLead) {
                    Text("No Alert").tag(Int?.none)
                    Divider()
                    ForEach(LotteryReminders.openingLeads, id: \.self) { lead in
                        Text(verbatim: ReminderLead.label(of: lead)).tag(Int?.some(lead))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                SettingRowValue(openingLeadName, accessory: "chevron.up.chevron.down")
                    .fixedSize()
            }
            .buttonStyle(.plain)
        }
        .settingRowPadding()
        .disabled(!reminders.isEnabled)
        .opacity(reminders.isEnabled ? 1 : 0.4)
        .sensoryFeedback(.selection, trigger: reminders.openingLead)
    }

    private var openingLeadName: Text {
        reminders.openingLead.map { Text(verbatim: ReminderLead.label(of: $0)) } ?? Text("No Alert")
    }

    // MARK: - Goods sale

    /// On until the reader turns it off — see ``EventReminders``: the times
    /// of the goods sale at the hall. Asks, turned back on with nothing asked
    /// yet, as the results-day switch does.
    private var eventRemindersRow: some View {
        @Bindable var eventReminders = eventReminders
        let isRefused = eventReminders.isEnabled && reminders.authorization == .denied
        return Toggle(isOn: $eventReminders.isEnabled) {
            SettingRowLabel("bag", "Goods Sale Reminders",
                            status: isRefused ? Text("Notifications are off in Settings") : nil,
                            needsAttention: true) {
                if isRefused {
                    openSettings(Self.notificationSettings)
                }
            }
        }
        .settingSwitch()
        .settingRowPadding()
    }

    /// How long before a time of the goods sale its notification comes — one
    /// answer for every time (``EventReminders/goodsLead``), as Deadline Alert
    /// is for the rounds; dimmed while the switch above it is off.
    private var goodsAlertRow: some View {
        @Bindable var eventReminders = eventReminders
        return SettingRowLabel("alarm", "Goods Sale Alert") {
            Menu {
                Picker("Goods Sale Alert", selection: $eventReminders.goodsLead) {
                    Text("No Alert").tag(Int?.none)
                    Divider()
                    ForEach(EventReminders.goodsLeads, id: \.self) { lead in
                        Text(verbatim: ReminderLead.label(of: lead)).tag(Int?.some(lead))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                SettingRowValue(eventReminders.goodsLead.map { Text(verbatim: ReminderLead.label(of: $0)) }
                                    ?? Text("No Alert"),
                                accessory: "chevron.up.chevron.down")
                    .fixedSize()
            }
            .buttonStyle(.plain)
        }
        .settingRowPadding()
        .disabled(!eventReminders.isEnabled)
        .opacity(eventReminders.isEnabled ? 1 : 0.4)
        .sensoryFeedback(.selection, trigger: eventReminders.goodsLead)
    }

    // MARK: - My events

    /// On until the reader turns it off — see ``ActivityReminders``. Asks,
    /// turned back on with nothing asked yet, as the results-day switch does.
    private var activityRemindersRow: some View {
        @Bindable var activityReminders = activityReminders
        let refusal = activityRemindersRefusal
        return Toggle(isOn: $activityReminders.isEnabled) {
            SettingRowLabel("clock.badge", "Live Activity Reminders",
                            status: refusal?.status, needsAttention: true) {
                if let refusal {
                    openSettings(refusal.mend)
                }
            }
        }
        .settingSwitch()
        .settingRowPadding()
    }

    /// Only a refusal the reader can mend, and where: notifications off, on
    /// the app's notification page, or Live Activities off, on the app's own
    /// page, where their switch is.
    private var activityRemindersRefusal: (status: Text, mend: URL)? {
        guard activityReminders.isEnabled else { return nil }
        if reminders.authorization == .denied {
            return (Text("Notifications are off in Settings"), Self.notificationSettings)
        }
        if !EventActivities.shared.isEnabled {
            return (Text("Live Activities are off in Settings"), Self.appSettings)
        }
        return nil
    }

    /// On until the reader turns it off — see ``ChangeAlerts``. Asks, turned
    /// back on with nothing asked yet, as the results-day switch does.
    private var changeAlertsRow: some View {
        @Bindable var changeAlerts = changeAlerts
        let isRefused = changeAlerts.isEnabled && reminders.authorization == .denied
        return Toggle(isOn: $changeAlerts.isEnabled) {
            SettingRowLabel("calendar.badge.exclamationmark", "Change Alerts",
                            status: isRefused ? Text("Notifications are off in Settings") : nil,
                            needsAttention: true) {
                if isRefused {
                    openSettings(Self.notificationSettings)
                }
            }
        }
        .settingSwitch()
        .settingRowPadding()
    }

    // MARK: - Following

    /// Off until the reader turns it on — see ``NewDateAlerts``. Asks for
    /// notifications as it is turned on, where nobody has answered yet.
    private var newDateAlertsRow: some View {
        @Bindable var newDateAlerts = newDateAlerts
        let refusal = newDateAlertsRefusal
        return Toggle(isOn: $newDateAlerts.isEnabled) {
            SettingRowLabel("bell.badge", "New Date Alerts",
                            status: refusal?.status, needsAttention: true) {
                if let refusal {
                    openSettings(refusal.mend)
                }
            }
        }
        .settingSwitch()
        .settingRowPadding()
    }

    /// Only a refusal the reader can mend, and where: notifications off, on
    /// the app's notification page, or Background App Refresh off, on the
    /// app's own page, where its switch is.
    private var newDateAlertsRefusal: (status: Text, mend: URL)? {
        guard newDateAlerts.isEnabled else { return nil }
        if reminders.authorization == .denied {
            return (Text("Notifications are off in Settings"), Self.notificationSettings)
        }
        if newDateAlerts.backgroundRefresh != .available {
            return (Text("Background App Refresh is off in Settings"), Self.appSettings)
        }
        return nil
    }
}

#Preview {
    NavigationStack {
        NotificationSettingsView()
    }
}
