import SwiftUI

/// An amount of money the reader writes down, and the currency it was paid
/// in: a ticket's price on Ticket Details — the event's own, or a pass's —
/// and on a round's page what the round cost beside it
/// (``LotteryEntry/extraCost``). Under it, one show's share where the amount
/// is for several, and about what it comes to in the reader's default
/// currency where it was paid in another.
struct MoneySection: View {
    let title: LocalizedStringKey
    /// The shows a pass is for, beside the title.
    var showNames: String?
    @Binding var amount: Money?
    /// Whether it is over a price or under it, as a second-hand ticket's
    /// markup is: a sign before it, and a button that turns it.
    var isSigned = false
    /// How many shows the amount is shared evenly among.
    var shareCount = 1
    /// The currency of the hall's country, which the menu marks.
    let venueCurrency: String?

    /// What an amount with none written starts in, and what the hint under it
    /// converts into — see ``Currencies/storageKey``.
    @AppStorage(Currencies.storageKey) private var defaultCurrency = Currencies.yen
    /// A currency picked before any amount was typed. Held here rather than
    /// written down: a currency is half of the answer "what it cost", and
    /// without the amount it says nothing.
    @State private var pendingCurrency: String?
    /// Which way a signed amount goes, while there is none to say it.
    @State private var isPendingUnder = false
    /// The amount as it is typed, written down at each key rather than as the
    /// field is left: the checkmark over the keyboard takes what the field
    /// shows. Set out with its separators once it is left.
    @State private var text = ""
    @FocusState private var isFocused: Bool

    /// The currency the field is in: the one written, and otherwise the one
    /// picked for it or the reader's default.
    private var currency: String { amount?.currency ?? pendingCurrency ?? defaultCurrency }

    var body: some View {
        TicketForm.section(title) {
            if let showNames {
                Text(verbatim: showNames)
                    .scalingFont(size: 13, weight: .medium)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } content: {
            TicketForm.field(trailingInset: 6) {
                Text(verbatim: (isSigned ? isUnder ? "−" : "+" : "") + Currencies.symbol(of: currency))
                    .scalingFont(size: 16, weight: .medium)
                    .foregroundStyle(.tertiary)
                    .fixedSize()
                    .frame(minWidth: 20)
                    .accessibilityHidden(true)
            } content: {
                field
                if isSigned { signButton }
                currencyMenu
            }
            if share != nil || conversion != nil {
                VStack(alignment: .leading, spacing: 4) {
                    if let share { share }
                    if let conversion { Text(verbatim: conversion) }
                }
                .scalingFont(size: 13)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
            }
        }
        .task(id: needsRates) {
            if needsRates { await ExchangeRates.shared.refreshIfStale() }
        }
    }

    // MARK: - The field

    private var field: some View {
        TextField(title, text: $text, prompt: Text(verbatim: "0"))
            .keyboardType(Currencies.fractionDigits(of: currency) > 0 ? .decimalPad : .numberPad)
            .monospacedDigit()
            .focused($isFocused)
            .onAppear(perform: setOut)
            .onChange(of: text) { _, typed in
                guard isFocused else { return }
                // A minus says which way the amount goes, and is said beside
                // the field from here.
                let hasMinus = isSigned && typed.contains(where: Self.minuses.contains)
                write(style.parseStrategy.parse(typed), isUnder: isUnder || hasMinus)
                if hasMinus { text.removeAll(where: Self.minuses.contains) }
            }
            // Filled in from a scan, or in another currency's decimals.
            .onChange(of: amount) { if !isFocused { setOut() } }
            .onChange(of: currency) { setOut() }
            .onChange(of: isFocused) { if !isFocused { setOut() } }
    }

    private static let minuses: Set<Character> = ["-", "−", "－"]

    private var style: MoneyAmount { .money(in: currency) }

    private func setOut() { text = style.format(amount.map { isSigned ? abs($0.amount) : $0.amount }) }

    /// Writes `typed` in the currency the field shows, which it stays in for
    /// the next one typed where this takes the amount away.
    private func write(_ typed: Decimal?, isUnder: Bool) {
        let currency = currency
        pendingCurrency = currency
        isPendingUnder = isUnder
        let written = typed.map { Money(amount: isUnder ? -abs($0) : $0, currency: currency) }
        if written != amount { amount = written }
    }

    /// Whether a signed amount is under the price.
    private var isUnder: Bool {
        guard isSigned else { return false }
        guard let amount, amount.amount != 0 else { return isPendingUnder }
        return amount.amount < 0
    }

    /// Turns the amount over the price into one under it, and back: the
    /// number pad has no minus.
    private var signButton: some View {
        Button {
            isPendingUnder = !isUnder
            if let held = amount { amount = Money(amount: -held.amount, currency: held.currency) }
        } label: {
            Image(systemName: "plus.forwardslash.minus")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.brandTint)
                .frame(width: 44, height: 34)
                .background(TicketForm.controlFill, in: .rect(cornerRadius: 10, style: .continuous))
                .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Below the Price",
                                 comment: "VoiceOver: a switch saying a second-hand ticket was bought for less than its price."))
        .accessibilityAddTraits(isUnder ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isUnder)
    }

    /// The menu after the amount, drawn as a stepper is — a control inside the
    /// field. The reader's default and the currency of the hall's country
    /// first, each saying which it is — see ``CurrencyChoices``.
    private var currencyMenu: some View {
        Menu {
            CurrencyChoices(selection: currencyChoice, defaultCurrency: defaultCurrency, venue: venueCurrency)
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: currency)
                    .font(.system(size: 14, weight: .semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(Color.brandTint)
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .frame(height: 34)
            .background(TicketForm.controlFill, in: .rect(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Currency"))
        .accessibilityValue(Text(verbatim: Currencies.name(of: currency)))
        .sensoryFeedback(.selection, trigger: currency)
    }

    /// The currency chosen from the menu: written beside an amount already
    /// there — the reader correcting what it was paid in, so the amount is
    /// kept rather than converted — or held for the one still to be typed.
    private var currencyChoice: Binding<String> {
        Binding {
            currency
        } set: { code in
            pendingCurrency = code
            amount?.currency = code
        }
    }

    // MARK: - Under it

    /// One show's share, where the amount is for several.
    private var share: Text? {
        guard shareCount > 1, let amount, amount.amount != 0 else { return nil }
        return Text("\(amount.shared(among: shareCount).formatted) for each of \(shareCount) shows",
                    comment: "Under what a ticket round for several shows cost: one show's even share of it, and how many shows there are.")
    }

    /// About what it comes to in the reader's default currency, where it was
    /// paid in another and the rates are in.
    private var conversion: String? {
        guard needsRates, let converted = amount?.converted(to: defaultCurrency, at: ExchangeRates.shared.rates)
        else { return nil }
        return "≈ " + Currencies.format(whole: converted, in: defaultCurrency)
    }

    private var needsRates: Bool { amount.map { $0.currency != defaultCurrency } ?? false }
}
