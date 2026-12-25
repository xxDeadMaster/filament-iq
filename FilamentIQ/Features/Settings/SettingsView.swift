import SwiftData
import SwiftUI

/// One subject per page, so nothing has to be searched for in a long form.
enum SettingsPage: String, CaseIterable, Identifiable {
    case business, rates, quotes, reminders, appearance
    var id: Self { self }

    var title: String {
        switch self {
        case .business: "Business"
        case .rates: "Rates and pricing"
        case .quotes: "Tax and quotes"
        case .reminders: "Reminders"
        case .appearance: "Units and appearance"
        }
    }

    var detail: String {
        switch self {
        case .business: "Name, contact details, logo and currency"
        case .rates: "Electricity, labor, printers and markup"
        case .quotes: "Tax rate, valid days and terms"
        case .reminders: "Stock, maintenance and quotes"
        case .appearance: "Metric or US units, accent color"
        }
    }

    var symbol: String {
        switch self {
        case .business: "building.2"
        case .rates: "dollarsign.circle"
        case .quotes: "percent"
        case .reminders: "bell"
        case .appearance: "paintpalette"
        }
    }

}

struct SettingsView: View {
    @Environment(\.accent) private var accent

    private var catalogLicense: String {
        Bundle.main.url(forResource: "filament-catalog-license", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "MIT license"
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        ScreenBackground {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    CardView {
                        ForEach(SettingsPage.allCases) { page in
                            NavigationLink(value: page) {
                                RowLabel(title: page.title, detail: page.detail) { IconTile(symbol: page.symbol, color: accent.foreground) }
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityIdentifier("settings.page.\(page.rawValue)")
                            if page != SettingsPage.allCases.last { Divider().overlay(Palette.border) }
                        }
                    }
                    CardView {
                        SectionTitle(text: "About")
                        DetailRow(label: "Version", value: version)
                        if let link = URL(string: "https://github.com/xxDeadMaster/filament-iq/releases") {
                            Link(destination: link) { Label("Updates and release notes", systemImage: "arrow.up.right.square") }
                                .font(.subheadline).frame(minHeight: 44)
                        }
                        Text("Your records stay on this iPhone. The app has no account, ads or tracking.")
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                        DisclosureGroup("Filament data: Open Filament Database") {
                            Text(catalogLicense).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                    credit
                }
                .padding(Spacing.l)
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var credit: some View {
        VStack(spacing: Spacing.s) {
            Image("AppLogo").resizable().scaledToFit()
                .frame(width: 56, height: 56).clipShape(.rect(cornerRadius: 13)).accessibilityHidden(true)
            Text("Made with \(Image(systemName: "heart.fill")) by").font(.footnote).foregroundStyle(Palette.textSecondary)
            Text("XxDeadMaster's Printing Lair").font(.headline).foregroundStyle(Palette.textPrimary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity).padding(.vertical, Spacing.l)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Made with love by XxDeadMaster's Printing Lair")
        .accessibilityIdentifier("settings.credit")
    }
}

struct SettingsPageView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppLaunch.self) private var launch
    @Query private var allSettings: [BusinessSettings]
    let page: SettingsPage

    @State private var draft = SettingsDraft()
    @State private var savedDraft = SettingsDraft()
    @State private var hasLoaded = false
    @State private var errors: [SettingsDraft.Field: String] = [:]
    @State private var saveError: String?
    @State private var saveCount = 0
    @State private var reminderProblem: String?

    var body: some View {
        ScreenBackground {
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(spacing: Spacing.l) {
                        switch page {
                        case .business: businessCard; currencyCard
                        case .rates: ratesCard; pricingCard
                        case .quotes: quoteCard
                        case .reminders: remindersCard
                        case .appearance: appearanceCard
                        }
                    }
                    .padding(Spacing.l)
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) { saveBar(scroller) }
            }
        }
        .navigationTitle(page.title)
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneButton()
        .onAppear(perform: load)
        .onChange(of: draft) { errors = [:] }
        .sensoryFeedback(.success, trigger: saveCount)
        .failureAlert("Settings were not saved", message: $saveError)
        .failureAlert("Reminders are off", message: $reminderProblem)
    }

    private var businessCard: some View {
        CardView {
            SectionTitle(text: "Shown on your quotes and invoices")
            input("Business name", $draft.businessName, .businessName, capitalization: .words)
            input("Email", $draft.email, .email, keyboard: .emailAddress, capitalization: .never)
            input("Phone", $draft.phone, .phone, keyboard: .phonePad)
            InputField(label: "Address", text: $draft.address, capitalization: .words, isMultiline: true, identifier: "settings.address")
            PhotoField(label: "Logo", data: $draft.logo, keepsTransparency: true)
        }
    }

    private var currencyCard: some View {
        CardView {
            SectionTitle(text: "Currency")
            pickerRow("Currency") {
                Picker("Currency", selection: $draft.currencyCode) {
                    ForEach(currencies, id: \.self) { code in
                        Text("\(code) \(Locale.current.localizedString(forCurrencyCode: code) ?? "")").tag(code)
                    }
                }
            }
            Text("Changing this does not convert amounts you have already recorded.")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private var ratesCard: some View {
        CardView {
            SectionTitle(text: "Default rates")
            input("Electricity", $draft.electricityRate, .electricityRate, unit: "\(draft.currencyCode) per kWh")
            input("Labor", $draft.laborRate, .laborRate, unit: "\(draft.currencyCode) per hour")
            input("Printer operation", $draft.printerRate, .printerRate, unit: "\(draft.currencyCode) per hour")
            Text("The printer rate can cover wear and maintenance. Leave electricity out, because it is added separately.")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
        }
    }

    private var pricingCard: some View {
        CardView {
            SectionTitle(text: "Default pricing")
            input("Markup", $draft.markup, .markup, unit: "%")
            input("Failure allowance", $draft.failureAllowance, .failureAllowance, unit: "%")
        }
    }

    private var quoteCard: some View {
        CardView {
            SectionTitle(text: "Tax and quotes")
            InputField(label: "Tax name, such as Sales tax", text: $draft.taxName, identifier: "settings.taxName")
            input("Tax rate", $draft.taxRate, .taxRate, unit: "%")
            input("Quotes stay valid for", $draft.quoteValidity, .quoteValidity, unit: "days", keyboard: .numberPad)
            InputField(label: "Quote terms", text: $draft.quoteTerms, isMultiline: true, identifier: "settings.quoteTerms")
        }
    }

    private var remindersCard: some View {
        CardView {
            SectionTitle(text: "Reminders")
            Toggle("Low stock", isOn: $draft.notifyLowStock)
            Toggle("Printer maintenance", isOn: $draft.notifyMaintenance)
            Toggle("Quotes about to expire", isOn: $draft.notifyQuoteExpiry)
            Text("Sent at 9 in the morning. They are updated each time you use the app.").font(.footnote)
        }
        .font(.subheadline).foregroundStyle(Palette.textSecondary)
    }

    private var appearanceCard: some View {
        CardView {
            SectionTitle(text: "Show amounts in")
            Picker("Show amounts in", selection: $draft.measurement) {
                Text("Metric (g, ml, m)").tag(MeasurementSystem.metric)
                Text("US (oz, fl oz, ft)").tag(MeasurementSystem.imperial)
            }
            .pickerStyle(.segmented)
            SectionTitle(text: "Accent color").padding(.top, Spacing.m)
            Picker("Accent color", selection: $draft.accent) {
                Text("Violet").tag(AccentChoice.violet)
                Text("Cyan").tag(AccentChoice.cyan)
            }
            .pickerStyle(.segmented)
            Text("For stronger outlines and text, turn on Increase Contrast in the iPhone's Settings app under Accessibility, Display and Text Size.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
        }
    }

    private func saveBar(_ scroller: ScrollViewProxy) -> some View {
        Button(hasChanges ? "Save" : "Saved") { save(scroller) }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!hasChanges)
            .accessibilityIdentifier("settings.save")
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.m)
            .background(Palette.background)
    }

    private var hasChanges: Bool { draft != savedDraft || (page == .business && draft.businessName.isEmpty) }

    /// Includes a currency restored from a backup even when it is not in the short list.
    private var currencies: [String] {
        let list = SettingsDraft.supportedCurrencies
        return list.contains(draft.currencyCode) ? list : [draft.currencyCode] + list
    }

    private func load() {
        guard !hasLoaded, let settings = allSettings.first else { return }
        savedDraft = SettingsDraft(settings: settings)
        draft = savedDraft
        hasLoaded = true
    }

    private func save(_ scroller: ScrollViewProxy) {
        hideKeyboard()
        switch draft.validated(for: page) {
        case .failure(let problems):
            errors = problems.messages
            if let first = SettingsDraft.Field.allCases.first(where: { problems.messages[$0] != nil }) {
                withAnimation { scroller.scrollTo(first, anchor: .center) }
            }
        case .success(let values):
            do {
                let service = SettingsService(context: context)
                let settings = try service.current()
                try service.save(values, to: settings)
                savedDraft = SettingsDraft(settings: settings)
                draft = savedDraft
                errors = [:]
                saveCount += 1
                Task {
                    if values.notifyLowStock || values.notifyMaintenance || values.notifyQuoteExpiry,
                       !(await NotificationService.shared.requestPermission()) {
                        reminderProblem = "Your choices are saved, but iOS is blocking notifications. Turn them on in the Settings app under Filament IQ."
                    }
                    await launch.updateReminders()
                }
            } catch {
                saveError = error.localizedDescription
            }
        }
    }

    private func input(
        _ label: String,
        _ text: Binding<String>,
        _ field: SettingsDraft.Field,
        unit: String? = nil,
        keyboard: UIKeyboardType? = nil,
        capitalization: TextInputAutocapitalization = .sentences
    ) -> some View {
        InputField(
            label: label, text: text, unit: unit, error: errors[field], keyboard: keyboard,
            capitalization: capitalization, identifier: "settings.\(field.rawValue)"
        )
        .id(field)
    }

    private func pickerRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
            Spacer()
            content().labelsHidden()
        }
        .frame(minHeight: 48)
    }
}
