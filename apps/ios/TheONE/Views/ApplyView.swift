import SwiftUI

/// Who is applying: a private member or a business partner.
enum ApplicantKind: String, Identifiable {
    case member, partner
    var id: String { rawValue }
}

/// One option of a choice list: the value the server stores and the English
/// label, translated through the catalog.
private struct ApplyOption: Identifiable {
    let value: String
    let label: String
    var id: String { value }
}

/// The application form, inside the app.
///
/// The same application the website takes, sent to the same review queue. It
/// deliberately says nothing about prices or payment: that is settled after
/// approval, by email, outside the app.
struct ApplyView: View {
    let kind: ApplicantKind

    @Environment(\.dismiss) private var dismiss

    // Shared
    @State private var email = ""
    @State private var phone = ""
    @State private var country = ""
    @State private var city = ""
    @State private var consent = false

    // Member
    @State private var fullName = ""
    @State private var dateOfBirth = Calendar(identifier: .gregorian)
        .date(from: DateComponents(year: 1985, month: 1, day: 1)) ?? .now
    @State private var dateOfBirthChosen = false
    @State private var showsDatePicker = false
    @State private var focusAreas: Set<String> = []
    @State private var goal: String?
    @State private var horizon: String?
    @State private var referralSource: String?
    @State private var context = ""

    // Partner
    @State private var companyName = ""
    @State private var brandName = ""
    @State private var category: String?
    @State private var teamSize: String?
    @State private var street = ""
    @State private var postalCode = ""
    @State private var website = ""
    @State private var ownerName = ""
    @State private var contactPersonName = ""
    @State private var serviceDescription = ""
    @State private var targetClientele = ""
    @State private var expectations = ""

    @State private var isSending = false
    @State private var errorText: String?
    @State private var submitted = false

    var body: some View {
        NavigationStack {
            Group {
                if submitted {
                    // Its own screen, not the top of the scrolled form: the
                    // form would otherwise stay scrolled to where it was sent.
                    VStack {
                        Spacer()
                        thanks
                        Spacer()
                    }
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            header
                            if kind == .member { memberForm } else { partnerForm }
                            footer
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 20)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(tr("Cancel")) { dismiss() }
                                .accessibilityIdentifier("apply.close")
                        }
                    }
                }
            }
            .paperBackground()
        }
    }

    // MARK: - Header and footer

    private var header: some View {
        VStack(spacing: 8) {
            Text(tr(kind == .member ? "MEMBERSHIP APPLICATION" : "BUSINESS PARTNER APPLICATION"))
                .font(.theone(10.5, weight: .semibold))
                .tracking(MemberLanguage.spacing(2.6))
                .foregroundStyle(Theme.petrolLight)
                .multilineTextAlignment(.center)
            Text(tr(kind == .member ? "Apply as a member" : "Apply as a business partner"))
                .font(.theoneHeading(26))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
            Text(tr("Every application is read personally by our team. Your details stay confidential."))
                .font(.theone(14))
                .foregroundStyle(Theme.inkSoft)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var footer: some View {
        VStack(spacing: 14) {
            Toggle(isOn: $consent) {
                Text(tr(kind == .member
                    ? "I agree that TheONE stores these details and uses them to review my application."
                    : "I confirm that I may represent this company and that TheONE may store and review these details."))
                    .font(.theone(13))
                    .foregroundStyle(Theme.ink)
            }
            .tint(Theme.aqua)
            .accessibilityIdentifier("apply.consent")

            Link(destination: URL(string: "https://www.theone-superapp.com/\(MemberLanguage.isGerman ? "de" : "en")/privacy")!) {
                Text(tr("Privacy policy"))
                    .font(.theone(13, weight: .medium))
                    .foregroundStyle(Theme.accentText)
                    .underline()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let errorText {
                Text(errorText)
                    .font(.theone(13))
                    .foregroundStyle(Color(red: 0.85, green: 0.3, blue: 0.3))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("apply.error")
            }

            Button {
                Task { await submit() }
            } label: {
                Text(tr(isSending ? "Sending…" : "Send application"))
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isSending)
            .accessibilityIdentifier("apply.submit")
        }
        .glassCard(padding: 20)
    }

    private var thanks: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.seal")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Theme.aqua)
            Text(tr("Thank you"))
                .font(.theoneHeading(28))
                .foregroundStyle(Theme.heading)
            Text(tr("We are reviewing your application and will reply by email."))
                .font(.theone(16))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
            Text(tr("No email after a few minutes? Please check your spam folder."))
                .font(.theone(13))
                .foregroundStyle(Theme.inkFaint)
                .multilineTextAlignment(.center)
            Button(tr("Done")) { dismiss() }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 12)
        }
        .accessibilityIdentifier("apply.thanks")
    }

    // MARK: - Member

    private var memberForm: some View {
        VStack(spacing: 16) {
            section("Your details") {
                textField("Full name", text: $fullName, id: "fullName", content: .name)
                textField("Email address", text: $email, id: "email", content: .emailAddress, keyboard: .emailAddress)
                textField("Phone number", text: $phone, id: "phone", content: .telephoneNumber, keyboard: .phonePad,
                          hint: "With country code, e.g. +49.")
                dateOfBirthField
            }

            section("Where you live") {
                textField("Country", text: $country, id: "country", content: .countryName)
                textField("City", text: $city, id: "city", content: .addressCity)
            }

            section("Your priorities") {
                VStack(alignment: .leading, spacing: 8) {
                    label("Which areas matter most to you right now?")
                    Text(tr("Choose one or more."))
                        .font(.theone(12))
                        .foregroundStyle(Theme.inkFaint)
                    ForEach(Self.focusOptions) { option in
                        Button {
                            if focusAreas.contains(option.value) {
                                focusAreas.remove(option.value)
                            } else {
                                focusAreas.insert(option.value)
                            }
                        } label: {
                            HStack {
                                Image(systemName: focusAreas.contains(option.value) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(focusAreas.contains(option.value) ? Theme.aqua : Theme.inkFaint)
                                Text(tr(option.label))
                                    .font(.theone(15))
                                    .foregroundStyle(Theme.ink)
                                Spacer()
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("apply.focus.\(option.value)")
                    }
                }
                choice("What brings you to TheONE?", options: Self.goalOptions, selection: $goal, id: "goal")
                choice("When would you like to act?", options: Self.horizonOptions, selection: $horizon, id: "horizon")
                choice("How did you hear about us?", options: Self.referralOptions, selection: $referralSource, id: "referral")
            }

            section("Anything we should know? (optional)") {
                textArea(text: $context, id: "context", placeholder: "A decision you are weighing, a specialist you are looking for…")
            }
        }
    }

    private var dateOfBirthField: some View {
        VStack(alignment: .leading, spacing: 7) {
            label("Date of birth")
            Button {
                withAnimation(.easeOut(duration: 0.2)) { showsDatePicker.toggle() }
            } label: {
                HStack {
                    Text(dateOfBirthChosen
                         ? dateOfBirth.formatted(date: .long, time: .omitted)
                         : tr("Please choose"))
                        .foregroundStyle(dateOfBirthChosen ? Theme.ink : Theme.inkFaint)
                    Spacer()
                    Image(systemName: "calendar")
                        .foregroundStyle(Theme.inkFaint)
                }
                .font(.theone(16))
                .modifier(FieldBox())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("apply.dateOfBirth")

            if showsDatePicker {
                DatePicker("", selection: $dateOfBirth, in: ...Self.latestDateOfBirth, displayedComponents: .date)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .onChange(of: dateOfBirth) { dateOfBirthChosen = true }
                    .onAppear { dateOfBirthChosen = true }
            }
            Text(tr("Membership is open to adults only."))
                .font(.theone(12))
                .foregroundStyle(Theme.inkFaint)
        }
    }

    // MARK: - Partner

    private var partnerForm: some View {
        VStack(spacing: 16) {
            section("Company") {
                textField("Registered company name", text: $companyName, id: "companyName", content: .organizationName)
                textField("Brand name (optional)", text: $brandName, id: "brandName")
                choice("Business area", options: Self.categoryOptions, selection: $category, id: "category")
                choice("How large is your team?", options: Self.teamSizeOptions, selection: $teamSize, id: "teamSize")
            }

            section("Office address") {
                textField("Street and number", text: $street, id: "street", content: .streetAddressLine1)
                textField("Postal code", text: $postalCode, id: "postalCode", content: .postalCode)
                textField("City", text: $city, id: "city", content: .addressCity)
                textField("Country", text: $country, id: "country", content: .countryName)
            }

            section("Contacts") {
                textField("Owner", text: $ownerName, id: "ownerName", content: .name)
                textField("Contact person", text: $contactPersonName, id: "contactPersonName", content: .name)
                textField("Business email", text: $email, id: "email", content: .emailAddress, keyboard: .emailAddress)
                textField("Business phone", text: $phone, id: "phone", content: .telephoneNumber, keyboard: .phonePad,
                          hint: "With country code, e.g. +49.")
                textField("Website (optional)", text: $website, id: "website", content: .URL, keyboard: .URL)
            }

            section("What you offer") {
                VStack(alignment: .leading, spacing: 7) {
                    label("Short description")
                    textArea(text: $serviceDescription, id: "serviceDescription",
                             placeholder: "What you offer, what makes it special, which accreditations or certificates you hold…")
                    counter(serviceDescription, minimum: 50)
                }
                VStack(alignment: .leading, spacing: 7) {
                    label("Who are your typical clients? (optional)")
                    textArea(text: $targetClientele, id: "targetClientele", placeholder: nil, height: 80)
                }
                VStack(alignment: .leading, spacing: 7) {
                    label("What do you expect from TheONE?")
                    textArea(text: $expectations, id: "expectations", placeholder: nil, height: 80)
                    counter(expectations, minimum: 20)
                }
            }
        }
    }

    // MARK: - Building blocks

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr(title))
                .font(.theone(17, weight: .semibold))
                .foregroundStyle(Theme.heading)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 20)
    }

    private func label(_ text: String) -> some View {
        Text(tr(text))
            .font(.theone(13, weight: .medium))
            .foregroundStyle(Theme.ink)
    }

    private func textField(
        _ title: String,
        text: Binding<String>,
        id: String,
        content: UITextContentType? = nil,
        keyboard: UIKeyboardType = .default,
        hint: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            label(title)
            TextField("", text: text)
                .textContentType(content)
                .keyboardType(keyboard)
                .textInputAutocapitalization(keyboard == .default ? .words : .never)
                .autocorrectionDisabled(keyboard != .default)
                .font(.theone(16))
                .foregroundStyle(Theme.ink)
                .modifier(FieldBox())
                .accessibilityIdentifier("apply.\(id)")
            if let hint {
                Text(tr(hint))
                    .font(.theone(12))
                    .foregroundStyle(Theme.inkFaint)
            }
        }
    }

    private func textArea(text: Binding<String>, id: String, placeholder: String?, height: CGFloat = 120) -> some View {
        ZStack(alignment: .topLeading) {
            if text.wrappedValue.isEmpty, let placeholder {
                Text(tr(placeholder))
                    .font(.theone(15))
                    .foregroundStyle(Theme.inkFaint)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 8)
                    .allowsHitTesting(false)
            }
            TextEditor(text: text)
                .font(.theone(15))
                .foregroundStyle(Theme.ink)
                .scrollContentBackground(.hidden)
                .frame(minHeight: height)
                .accessibilityIdentifier("apply.\(id)")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.paperSoft)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.line, lineWidth: 1)
                )
        )
    }

    private func counter(_ text: String, minimum: Int) -> some View {
        let count = text.trimmingCharacters(in: .whitespacesAndNewlines).count
        return Text(verbatim: "\(count) / \(minimum)")
            .font(.theone(12))
            .foregroundStyle(count >= minimum ? Theme.aqua : Theme.inkFaint)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func choice(
        _ title: String,
        options: [ApplyOption],
        selection: Binding<String?>,
        id: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            label(title)
            Menu {
                ForEach(options) { option in
                    Button(tr(option.label)) { selection.wrappedValue = option.value }
                }
            } label: {
                HStack {
                    Text(options.first { $0.value == selection.wrappedValue }.map { tr($0.label) } ?? tr("Please choose"))
                        .foregroundStyle(selection.wrappedValue == nil ? Theme.inkFaint : Theme.ink)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.inkFaint)
                }
                .font(.theone(16))
                .modifier(FieldBox())
            }
            .accessibilityIdentifier("apply.\(id)")
        }
    }

    // MARK: - Sending

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isEmail(_ value: String) -> Bool {
        value.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]{2,}$"#, options: .regularExpression) != nil
    }

    private static func isPhone(_ value: String) -> Bool {
        value.filter(\.isNumber).count >= 6
    }

    /// "example.com" becomes "https://example.com"; the server wants a full address.
    private var normalisedWebsite: String {
        let value = trimmed(website)
        guard !value.isEmpty else { return "" }
        return value.lowercased().hasPrefix("http") ? value : "https://\(value)"
    }

    /// The first thing still missing, in the member's language; nil when complete.
    private func validationMessage() -> String? {
        func missing(_ value: String, _ title: String, minimum: Int = 2) -> String? {
            trimmed(value).count < minimum ? tr("Please fill in: %@", tr(title)) : nil
        }

        var checks: [String?] = []
        if kind == .member {
            checks = [
                missing(fullName, "Full name"),
                Self.isEmail(trimmed(email)) ? nil : tr("Please enter a valid email address."),
                Self.isPhone(phone) ? nil : tr("Please enter a valid phone number with country code."),
                dateOfBirthChosen ? nil : tr("Please choose your date of birth."),
                missing(country, "Country"),
                missing(city, "City"),
                focusAreas.isEmpty ? tr("Please choose at least one area.") : nil,
                goal == nil ? tr("Please fill in: %@", tr("What brings you to TheONE?")) : nil,
                horizon == nil ? tr("Please fill in: %@", tr("When would you like to act?")) : nil,
                referralSource == nil ? tr("Please fill in: %@", tr("How did you hear about us?")) : nil,
            ]
        } else {
            let site = normalisedWebsite
            let siteValid = site.isEmpty || (URL(string: site)?.host?.contains(".") ?? false)
            checks = [
                missing(companyName, "Registered company name"),
                category == nil ? tr("Please fill in: %@", tr("Business area")) : nil,
                teamSize == nil ? tr("Please fill in: %@", tr("How large is your team?")) : nil,
                missing(street, "Street and number"),
                missing(postalCode, "Postal code"),
                missing(city, "City"),
                missing(country, "Country"),
                missing(ownerName, "Owner"),
                missing(contactPersonName, "Contact person"),
                Self.isEmail(trimmed(email)) ? nil : tr("Please enter a valid email address."),
                Self.isPhone(phone) ? nil : tr("Please enter a valid phone number with country code."),
                siteValid ? nil : tr("Please enter a full website address, e.g. https://example.com"),
                trimmed(serviceDescription).count < 50
                    ? tr("Please describe what you offer in a few sentences (at least 50 characters).") : nil,
                trimmed(expectations).count < 20
                    ? tr("Please tell us briefly what you expect from TheONE (at least 20 characters).") : nil,
            ]
        }
        if let first = checks.compactMap({ $0 }).first { return first }
        return consent ? nil : tr("Please agree to continue.")
    }

    private var payload: [String: Any] {
        var body: [String: Any] = [
            "type": kind.rawValue,
            "locale": MemberLanguage.isGerman ? "de" : "en",
            "email": trimmed(email),
            "phone": trimmed(phone),
            "country": trimmed(country),
            "city": trimmed(city),
            "consent": consent,
        ]
        if kind == .member {
            let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: dateOfBirth)
            body["fullName"] = trimmed(fullName)
            body["dateOfBirth"] = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
            body["focusAreas"] = Self.focusOptions.map(\.value).filter(focusAreas.contains)
            body["goal"] = goal ?? ""
            body["horizon"] = horizon ?? ""
            body["referralSource"] = referralSource ?? ""
            body["context"] = trimmed(context)
        } else {
            body["companyName"] = trimmed(companyName)
            body["brandName"] = trimmed(brandName)
            body["category"] = category ?? ""
            body["teamSize"] = teamSize ?? ""
            body["street"] = trimmed(street)
            body["postalCode"] = trimmed(postalCode)
            body["website"] = normalisedWebsite
            body["ownerName"] = trimmed(ownerName)
            body["contactPersonName"] = trimmed(contactPersonName)
            body["serviceDescription"] = trimmed(serviceDescription)
            body["targetClientele"] = trimmed(targetClientele)
            body["expectations"] = trimmed(expectations)
        }
        return body
    }

    private func submit() async {
        if let message = validationMessage() {
            errorText = message
            return
        }
        errorText = nil
        isSending = true
        defer { isSending = false }
        do {
            try await APIClient.shared.sendRaw("/applications", method: "POST", body: payload, authenticated: false)
            withAnimation { submitted = true }
        } catch {
            errorText = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - Options (values as the server stores them)

    private static var latestDateOfBirth: Date {
        Calendar(identifier: .gregorian).date(byAdding: .year, value: -18, to: .now) ?? .now
    }

    private static let focusOptions = [
        ApplyOption(value: "health", label: "Health & Longevity"),
        ApplyOption(value: "hotels", label: "Luxury hotels"),
        ApplyOption(value: "property", label: "Real estate"),
        ApplyOption(value: "lifestyle", label: "Lifestyle & travel"),
        ApplyOption(value: "beauty", label: "Beauty & skincare"),
        ApplyOption(value: "wellness", label: "Wellness resorts"),
        ApplyOption(value: "insurance", label: "Insurance"),
    ]

    private static let goalOptions = [
        ApplyOption(value: "clarity", label: "Clarity before a specific decision"),
        ApplyOption(value: "access", label: "Access to vetted specialists"),
        ApplyOption(value: "longevity", label: "A long term longevity plan"),
        ApplyOption(value: "network", label: "Curated connections"),
    ]

    private static let horizonOptions = [
        ApplyOption(value: "now", label: "In the next few weeks"),
        ApplyOption(value: "quarter", label: "In three to six months"),
        ApplyOption(value: "year", label: "Sometime this year"),
        ApplyOption(value: "exploring", label: "I am still looking around"),
    ]

    private static let referralOptions = [
        ApplyOption(value: "invitation", label: "A personal invitation"),
        ApplyOption(value: "member", label: "An existing member"),
        ApplyOption(value: "press", label: "Press or an event"),
        ApplyOption(value: "search", label: "Search engine"),
        ApplyOption(value: "social", label: "Social media"),
        ApplyOption(value: "other", label: "Somewhere else"),
    ]

    private static let categoryOptions = [
        ApplyOption(value: "clinic", label: "Clinic"),
        ApplyOption(value: "practice", label: "Private practice"),
        ApplyOption(value: "hotel", label: "Hotel"),
        ApplyOption(value: "resort", label: "Resort"),
        ApplyOption(value: "wellness", label: "Wellness & spa"),
        ApplyOption(value: "beauty", label: "Beauty & aesthetics"),
        ApplyOption(value: "realEstate", label: "Real estate"),
        ApplyOption(value: "insurance", label: "Insurance & finance"),
        ApplyOption(value: "other", label: "Something else"),
    ]

    private static let teamSizeOptions = [
        ApplyOption(value: "1-5", label: "1 to 5"),
        ApplyOption(value: "6-20", label: "6 to 20"),
        ApplyOption(value: "21-100", label: "21 to 100"),
        ApplyOption(value: "100+", label: "More than 100"),
    ]
}

/// The rounded input box used by every field of the form.
private struct FieldBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.paperSoft)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Theme.line, lineWidth: 1)
                    )
            )
    }
}
