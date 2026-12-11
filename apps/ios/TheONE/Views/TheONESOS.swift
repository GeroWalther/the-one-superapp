import CoreLocation
import MessageUI
import SwiftUI

// MARK: - Models

struct SOSSettings: Codable, Sendable, Equatable {
    struct Contact: Codable, Sendable, Equatable, Identifiable {
        /// Stable while typing: a row keyed by its text would be rebuilt on
        /// every keystroke and lose the keyboard.
        var id = UUID()
        var name: String
        var phone: String

        init(name: String, phone: String) {
            self.name = name
            self.phone = phone
        }

        private enum CodingKeys: String, CodingKey { case name, phone }
    }
    struct Health: Codable, Sendable, Equatable {
        var allergies = ""
        var medications = ""
        var conditions = ""
        var bloodType = ""
    }
    var contacts: [Contact] = []
    var health = Health()
    var shareHealth = false
}

struct SOSOutcome: Decodable, Sendable {
    struct Clinic: Decodable, Sendable {
        let name: String
        let city: String
        let phone: String
        let address: String?
        let conversationId: String
    }
    struct Notified: Decodable, Sendable { let name: String; let conversationId: String }
    struct Missing: Decodable, Sendable { let name: String; let phone: String }
    let id: String
    let clinic: Clinic?
    let notified: [Notified]
    let notOnTheONE: [Missing]
    let mapsUrl: String?
}

/// The emergency number of the country the phone is in, known without the
/// network: TheONE SOS never stands between a member and the ambulance.
enum EmergencyNumber {
    private static let numbers: [String: String] = [
        "US": "911", "CA": "911", "MX": "911",
        "GB": "999", "AE": "998", "SA": "997", "QA": "999", "BH": "999", "OM": "9999",
        "JP": "119", "CN": "120", "HK": "999", "SG": "995", "AU": "000", "NZ": "111",
        "TH": "1669", "BR": "192", "EG": "123",
    ]

    /// 112 everywhere in Europe and as the fallback; it reaches help on any mobile phone in most countries.
    static func number(for region: String?) -> String {
        numbers[(region ?? "").uppercased()] ?? "112"
    }
}

// MARK: - Location

@MainActor
final class SOSLocator: NSObject, CLLocationManagerDelegate {
    struct Place { let latitude: Double; let longitude: Double; let city: String?; let country: String?; let region: String? }

    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func locate() async -> Place? {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        let location: CLLocation? = await withCheckedContinuation { c in
            continuation = c
            manager.requestLocation()
        }
        guard let location else { return nil }
        let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first
        return Place(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            city: mark?.locality,
            country: mark?.country,
            region: mark?.isoCountryCode
        )
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            continuation?.resume(returning: locations.last)
            continuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            continuation?.resume(returning: nil)
            continuation = nil
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted {
                continuation?.resume(returning: nil)
                continuation = nil
            }
        }
    }
}

// MARK: - Model

@MainActor
@Observable
final class SOSModel {
    var settings = SOSSettings()
    private(set) var loaded = false
    private(set) var sending = false
    private(set) var outcome: SOSOutcome?
    var error: String?
    /// The country the phone is in, for the emergency number.
    private(set) var region: String? = Locale.current.region?.identifier

    private let locator = SOSLocator()
    private struct SettingsResponse: Codable { let settings: SOSSettings }
    private struct Response: Decodable { let sos: SOSOutcome }

    func load() async {
        if let response: SettingsResponse = try? await APIClient.shared.send("/sos/settings") {
            settings = response.settings
        }
        loaded = true
    }

    func save() async -> Bool {
        let body: [String: Any] = [
            "contacts": settings.contacts.map { ["name": $0.name, "phone": $0.phone] },
            "health": [
                "allergies": settings.health.allergies,
                "medications": settings.health.medications,
                "conditions": settings.health.conditions,
                "bloodType": settings.health.bloodType,
            ],
            "shareHealth": settings.shareHealth,
        ]
        do {
            let response: SettingsResponse = try await APIClient.shared.send("/sos/settings", method: "PUT", body: body)
            settings = response.settings
            error = nil
            return true
        } catch {
            self.error = tr("Please check the names and numbers with country code.")
            return false
        }
    }

    func trigger(note: String) async {
        guard !sending else { return }
        sending = true
        error = nil
        defer { sending = false }
        let place = await locator.locate()
        if let region = place?.region { self.region = region }
        var body: [String: Any] = ["note": note]
        if let place {
            body["latitude"] = place.latitude
            body["longitude"] = place.longitude
            if let city = place.city { body["city"] = city }
            if let country = place.country { body["country"] = country }
        }
        do {
            let response: Response = try await APIClient.shared.send("/sos", method: "POST", body: body)
            outcome = response.sos
        } catch {
            self.error = tr("TheONE SOS could not be sent. Please call the emergency number.")
        }
    }

    /// The text for contacts who are not on TheONE, sent from the member's own phone.
    func smsText(name: String) -> String {
        var text = tr("TheONE SOS: %@ needs medical help.", name)
        if let clinic = outcome?.clinic { text += " " + tr("Connected with %@, %@.", clinic.name, clinic.city) }
        if let maps = outcome?.mapsUrl { text += " " + maps }
        return text
    }
}

/// TheONE SOS's own colours: bordeaux for sending help, aqua for the
/// contacts and health card.
enum SOSColors {
    static let bordeaux = Color(hex: 0x7A1B2B)
    static let aqua = Vortex.aqua400
}

// MARK: - Start screen card

struct TheONESOSCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "TheONE SOS")
                        .font(.theone(12, weight: .semibold))
                        .tracking(MemberLanguage.spacing(2))
                        .foregroundStyle(Theme.accentText)
                    Text(tr("Help anywhere in the world. In your language."))
                        .font(.theoneHeading(16, medium: true))
                        .foregroundStyle(Theme.heading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(tr("One tap: the right clinic, live translation, your family informed"))
                        .font(.theone(12.5))
                        .foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                ZStack {
                    Circle().fill(
                        LinearGradient(colors: [Vortex.aqua700, Vortex.abyss], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    Text(verbatim: "SOS")
                        .font(.theone(18, weight: .bold))
                        .tracking(1.5)
                        .foregroundStyle(.white)
                }
                .frame(width: 66, height: 66)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.white.opacity(0.86))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Vortex.aqua700.opacity(0.15), lineWidth: 1))
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.sos")
    }
}

// MARK: - The SOS screen

struct SOSView: View {
    /// Opened from the bordeaux button on the start screen: one tap is
    /// enough, TheONE SOS goes out after a short countdown the member can
    /// stop, so a pocket tap never alarms the family.
    var sendAtOnce = false
    @State private var countdown: Int?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(SessionStore.self) private var session
    @State private var model = SOSModel()
    @State private var note = ""
    @State private var showSettings = false
    @State private var sms: SOSOutcome.Missing?

    private static let emergencyRed = Color(red: 0.75, green: 0.16, blue: 0.16)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: "TheONE SOS")
                            .font(.theone(13, weight: .semibold))
                            .tracking(MemberLanguage.spacing(2))
                            .foregroundStyle(Color(red: 0.75, green: 0.89, blue: 0.90))
                        Text(tr("Help anywhere in the world. In your language."))
                            .font(.theoneHeading(26, medium: true))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // Life in danger: the ambulance first, before anything TheONE does.
                    let number = EmergencyNumber.number(for: model.region)
                    Button {
                        if let url = URL(string: "tel:\(number)") { openURL(url) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "phone.fill").font(.system(size: 20, weight: .semibold))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tr("Emergency %@", number)).font(.theone(19, weight: .bold))
                                Text(tr("Life in danger? Call now.")).font(.theone(13))
                            }
                            Spacer()
                        }
                        .foregroundStyle(.white)
                        .padding(18)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Self.emergencyRed))
                    }
                    .accessibilityIdentifier("sos.emergency")

                    if let outcome = model.outcome {
                        result(outcome)
                    } else if let left = countdown {
                        counting(left)
                    } else {
                        request
                    }

                    Button { showSettings = true } label: {
                        Label(tr("Emergency contacts and health card"), systemImage: "person.crop.rectangle.stack")
                            .font(.theone(16, weight: .semibold))
                            .foregroundStyle(Vortex.abyss)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(SOSColors.aqua))
                    }
                    .accessibilityIdentifier("sos.settings")
                }
                .padding(20)
            }
            .background(
                LinearGradient(colors: [Vortex.aqua700, Color(hex: 0x0E4A52), Vortex.abyss], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .tint(.white)
                        .accessibilityLabel("Close")
                }
            }
            .sheet(isPresented: $showSettings) { SOSSettingsView(model: model) }
            .sheet(item: $sms) { contact in
                MessageComposer(recipients: [contact.phone], body: model.smsText(name: session.account?.firstName ?? "")) { sms = nil }
                    .ignoresSafeArea()
            }
            .task {
                // The countdown starts at once; the contacts load alongside,
                // so a slow connection never holds help back.
                if sendAtOnce { countdown = 5 }
                async let loading: Void = model.load()
                if sendAtOnce { await runCountdown() }
                await loading
            }
        }
    }

    /// Counts down and sends, unless the member stopped it or sent it already.
    private func runCountdown() async {
        while let left = countdown, left > 0 {
            try? await Task.sleep(for: .seconds(1))
            guard let now = countdown else { return }
            countdown = now - 1
        }
        guard countdown == 0 else { return }
        countdown = nil
        await model.trigger(note: note)
    }

    /// The countdown in big type, with "send now" and "cancel".
    private func counting(_ left: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("TheONE SOS goes out in %@ seconds.", String(left)))
                .font(.theoneHeading(22, medium: true))
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .accessibilityIdentifier("sos.countdown")
            Button {
                countdown = nil
                Task { await model.trigger(note: note) }
            } label: {
                Text(tr("Send now"))
                    .font(.theone(17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Capsule().fill(SOSColors.bordeaux))
                    .overlay(Capsule().stroke(.white.opacity(0.35), lineWidth: 1))
            }
            .accessibilityIdentifier("sos.sendNow")
            Button { countdown = nil } label: { Text(tr("Cancel")) }
                .buttonStyle(GhostButtonStyle())
                .accessibilityIdentifier("sos.cancel")
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.white.opacity(0.08)))
    }

    private var request: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("TheONE POWER AI finds the right clinic near you, connects you, translates every word and informs your family."))
                .font(.theone(15))
                .foregroundStyle(Color(red: 0.89, green: 0.94, blue: 0.95))
                .fixedSize(horizontal: false, vertical: true)

            TextField(tr("What happened? (optional)"), text: $note, axis: .vertical)
                .lineLimit(2...4)
                .font(.theone(15))
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white))
                .accessibilityIdentifier("sos.note")

            Button {
                Task { await model.trigger(note: note) }
            } label: {
                HStack {
                    if model.sending { ProgressView().tint(.white) }
                    Text(model.sending ? tr("Sending TheONE SOS…") : tr("Send TheONE SOS"))
                        .font(.theone(17, weight: .bold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Capsule().fill(SOSColors.bordeaux))
                .overlay(Capsule().stroke(.white.opacity(0.35), lineWidth: 1))
            }
            .disabled(model.sending)
            .accessibilityIdentifier("sos.send")

            if let error = model.error {
                Text(error).font(.theone(13, weight: .semibold)).foregroundStyle(.white)
            }
            if model.loaded, model.settings.contacts.isEmpty {
                Text(tr("Add up to three emergency contacts so TheONE can inform them."))
                    .font(.theone(13))
                    .foregroundStyle(Color(red: 0.75, green: 0.89, blue: 0.90))
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.white.opacity(0.08)))
    }

    private func result(_ outcome: SOSOutcome) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(tr("TheONE SOS has been sent."), systemImage: "checkmark.circle.fill")
                .font(.theone(17, weight: .semibold))
                .foregroundStyle(.white)

            if let clinic = outcome.clinic {
                VStack(alignment: .leading, spacing: 6) {
                    Text(clinic.name).font(.theone(17, weight: .semibold)).foregroundStyle(Theme.heading)
                    if let address = clinic.address { Text(address).font(.theone(14)).foregroundStyle(Theme.inkSoft) }
                    Text(tr("The clinic has your request and answers in Messages, translated into your language."))
                        .font(.theone(13)).foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                    if !clinic.phone.isEmpty, let url = URL(string: "tel:\(clinic.phone.filter { $0.isNumber || $0 == "+" })") {
                        Button { openURL(url) } label: { Text(tr("Call the clinic")) }
                            .buttonStyle(PrimaryButtonStyle())
                            .padding(.top, 4)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white))
            } else {
                Text(tr("No TheONE HEALTH clinic nearby yet. Please call the emergency number or go to the nearest hospital."))
                    .font(.theone(14)).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(outcome.notified, id: \.conversationId) { person in
                Label(tr("%@ has been informed in TheONE.", person.name), systemImage: "person.fill.checkmark")
                    .font(.theone(14)).foregroundStyle(.white)
            }
            ForEach(outcome.notOnTheONE, id: \.phone) { person in
                Button { sms = person } label: {
                    Label(tr("Inform %@ by text message", person.name), systemImage: "message.fill")
                }
                .buttonStyle(GhostButtonStyle())
                .disabled(!MFMessageComposeViewController.canSendText())
            }
        }
    }
}

extension SOSOutcome.Missing: Identifiable { var id: String { phone } }

// MARK: - Settings

struct SOSSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: SOSModel
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach($model.settings.contacts) { $contact in
                        VStack(alignment: .leading) {
                            TextField(tr("Name"), text: $contact.name)
                            TextField(tr("Mobile number with country code"), text: $contact.phone)
                                .keyboardType(.phonePad)
                        }
                    }
                    .onDelete { model.settings.contacts.remove(atOffsets: $0) }
                    if model.settings.contacts.count < 3 {
                        Button(tr("Add contact")) { model.settings.contacts.append(.init(name: "", phone: "")) }
                            .accessibilityIdentifier("sos.addContact")
                    }
                } header: {
                    Text(tr("Emergency contacts"))
                } footer: {
                    Text(tr("Contacts on TheONE get a message in TheONE; you can send everyone else a text message."))
                }

                Section {
                    TextField(tr("Allergies"), text: $model.settings.health.allergies, axis: .vertical)
                    TextField(tr("Medication"), text: $model.settings.health.medications, axis: .vertical)
                    TextField(tr("Conditions"), text: $model.settings.health.conditions, axis: .vertical)
                    TextField(tr("Blood type"), text: $model.settings.health.bloodType)
                    Toggle(tr("Share with the doctor in an emergency"), isOn: $model.settings.shareHealth)
                } header: {
                    Text(tr("Health card"))
                } footer: {
                    Text(tr("Only shared when you send TheONE SOS and this switch is on."))
                }

            }
            .navigationTitle(Text(verbatim: "TheONE SOS"))
            // Shown above the keyboard, so a wrong number is never missed.
            .alert(model.error ?? "", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button(tr("OK"), role: .cancel) {}
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Save")) {
                        Task {
                            saving = true
                            model.settings.contacts.removeAll { $0.name.isEmpty && $0.phone.isEmpty }
                            if await model.save() { dismiss() }
                            saving = false
                        }
                    }
                    .disabled(saving)
                    .accessibilityIdentifier("sos.save")
                }
            }
            .task { if !model.loaded { await model.load() } }
        }
    }
}

// MARK: - Text message from the member's own phone

struct MessageComposer: UIViewControllerRepresentable {
    let recipients: [String]
    let body: String
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.recipients = recipients
        controller.body = body
        controller.messageComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let onFinish: () -> Void
        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }
        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            onFinish()
        }
    }
}
