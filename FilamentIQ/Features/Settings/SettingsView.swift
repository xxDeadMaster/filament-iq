import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppLaunch.self) private var launch
    @Query private var allSettings: [BusinessSettings]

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
                        businessCard
                        ratesCard
                        pricingCard
                        quoteCard
                        remindersCard
                        appearanceCard
                    }
                    .padding(Spacing.l)
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) { saveBar(scroller) }
            }
        }
        .navigationTitle("Settings")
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
            SectionTitle(text: "Business")
            input("Business name", $draft.businessName, .businessName, capitalization: .words)
            input("Email", $draft.email, .email, keyboard: .emailAddress, capitalization: .never)
            input("Phone", $draft.phone, .phone, keyboard: .phonePad)
            InputField(label: "Address", text: $draft.address, capitalization: .words, isMultiline: true, identifier: "settings.address")
            PhotoField(label: "Logo", data: $draft.logo, keepsTransparency: true)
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
            pickerRow("Show amounts in") {
                Picker("Show amounts in", selection: $draft.measurement) {
                    Text("Metric (g, ml, m)").tag(MeasurementSystem.metric)
                    Text("US (oz, fl oz, ft)").tag(MeasurementSystem.imperial)
                }
            }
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
            SectionTitle(text: "Appearance")
            Picker("Accent color", selection: $draft.accent) {
                Text("Violet").tag(AccentChoice.violet)
                Text("Cyan").tag(AccentChoice.cyan)
            }
            .pickerStyle(.segmented)
        }
    }

    private func saveBar(_ scroller: ScrollViewProxy) -> some View {
        Button(hasChanges ? "Save settings" : "Saved") { save(scroller) }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!hasChanges)
            .accessibilityIdentifier("settings.save")
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.m)
            .background(Palette.background)
    }

    private var hasChanges: Bool { draft != savedDraft || draft.businessName.isEmpty }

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
        switch draft.validated() {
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
