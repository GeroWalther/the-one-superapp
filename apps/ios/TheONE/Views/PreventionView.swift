import SwiftUI

// MARK: - Models

struct LongevityDoctor: Codable, Sendable, Hashable, Identifiable {
    let id: String
    let name: String
    let doctor: String?
    let city: String
    let country: String
    let focus: String
    let services: [String]
    let website: String
}

struct PreventionItem: Codable, Sendable, Hashable, Identifiable {
    let key: String
    let title: String
    let note: String
    let intervalMonths: Int?
    let lastDone: String?
    let nextDue: String?
    let status: String
    let services: [String]
    var id: String { key }
}

struct PreventionPlan: Codable, Sendable {
    let birthYear: Int?
    let sex: String?
    let country: String?
    let items: [PreventionItem]
    let doctors: [LongevityDoctor]
}

/// The check-ups in the member's language; the server's English is the fallback.
enum PreventionText {
    static func title(_ item: PreventionItem) -> String {
        switch item.key {
        case "checkup": tr("Longevity check-up with blood values")
        case "dental": tr("Dental check and professional cleaning")
        case "skin": tr("Skin cancer screening")
        case "eyes": tr("Eye check with eye pressure")
        case "heart": tr("Heart check")
        case "colon": tr("Colonoscopy")
        case "gyn": tr("Gynaecological check-up")
        case "mammography": tr("Mammography")
        case "prostate": tr("Prostate check")
        case "aorta": tr("Ultrasound of the abdominal aorta")
        case "vaccines": tr("Vaccinations")
        default: item.title
        }
    }

    static func note(_ item: PreventionItem) -> String {
        switch item.key {
        case "checkup": tr("Blood pressure, heart, blood values (lipids with ApoB and once Lp(a), HbA1c, vitamin D, ferritin, liver, kidneys, thyroid), weight and waist.")
        case "dental": tr("Healthy gums protect the heart and vessels as well.")
        case "skin": tr("The whole skin checked by a dermatologist.")
        case "eyes": tr("Finds glaucoma and other changes early.")
        case "heart": tr("ECG, heart ultrasound and, where useful, an exercise test or a scan of the arteries.")
        case "colon": tr("The most reliable way to prevent colon cancer; every ten years when the result is clear.")
        case "gyn": tr("Cervical smear (from 35 with HPV test every three years) and a breast examination.")
        case "mammography": tr("Breast screening every two years.")
        case "prostate": tr("Examination, and whether a PSA test makes sense, decided with the doctor.")
        case "aorta": tr("Once, to rule out a widening of the main artery.")
        case "vaccines": tr("Tetanus and diphtheria every ten years; from 60 also flu every autumn, shingles and pneumococci.")
        default: item.note
        }
    }

    static func service(_ key: String) -> String {
        switch key {
        case "checkup": tr("Check-up")
        case "bloodwork": tr("Blood values")
        case "cardio": tr("Heart")
        case "skin": tr("Skin")
        case "colon": tr("Colonoscopy")
        case "women": tr("Women's health")
        case "men": tr("Men's health")
        case "longevity": tr("Longevity")
        case "executive": tr("Executive check-up")
        default: key
        }
    }

    static func country(_ code: String) -> String {
        if code == "AE" { return "Dubai" }
        return Locale(identifier: MemberLanguage.tag).localizedString(forRegionCode: code) ?? code
    }
}

// MARK: - TheONE PREVENTION

/// TheONE PREVENTION: the check-ups that matter at the member's age, when
/// each is due, and longevity doctors TheONE recommends to book with.
struct PreventionView: View {
    @Environment(Greeter.self) private var greeter
    @State private var plan: PreventionPlan?
    @State private var error: String?
    @State private var birthYear = Calendar.current.component(.year, from: .now) - 45
    @State private var sex = "woman"
    @State private var marking: PreventionItem?
    @State private var markDate = Date.now
    @State private var reminded: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let plan {
                    if plan.birthYear == nil || plan.sex == nil {
                        setup(plan)
                    } else {
                        intro
                        Button {
                            greeter.talk(tr("Which check-ups are due for me, and which doctor would you recommend?"))
                        } label: {
                            Label(tr("Talk it through with James"), systemImage: "bubble.left.and.text.bubble.right")
                                .font(.theone(15, weight: .medium))
                                .foregroundStyle(Theme.accentText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Capsule().stroke(Theme.aqua, lineWidth: 1.2))
                        }
                        .padding(.horizontal, 20)
                        .accessibilityIdentifier("prevention.james")
                        ForEach(plan.items) { item in itemCard(item, plan: plan) }
                        doctorsSection(plan)
                        Text(tr("Guidance based on the usual screening programmes; your doctor decides what is right for you."))
                            .font(.theone(12))
                            .foregroundStyle(Theme.inkFaint)
                            .padding(.horizontal, 24)
                    }
                } else if let error {
                    Text(error).font(.theone(14)).foregroundStyle(Theme.inkSoft).padding(20)
                } else {
                    ProgressView().tint(Theme.aqua).frame(maxWidth: .infinity).padding(.top, 60)
                }
            }
            .padding(.vertical, 16)
        }
        .background(HomeBackground())
        .navigationTitle(Text(verbatim: "TheONE PREVENTION"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if plan == nil { await load() } }
        .refreshable { await load() }
        .sheet(item: $marking) { item in markSheet(item) }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "TheONE PREVENTION")
                .font(.theone(13, weight: .semibold))
                .tracking(1.6)
                .foregroundStyle(Theme.accentText)
            Text(tr("The check-ups that matter at your age, and when each is due. Mark what you have done and TheONE reminds you of the next one."))
                .font(.theone(15))
                .foregroundStyle(Theme.ink)
        }
        .glassCard()
        .padding(.horizontal, 20)
    }

    private func setup(_ plan: PreventionPlan) -> some View {
        let thisYear = Calendar.current.component(.year, from: .now)
        return VStack(alignment: .leading, spacing: 16) {
            Text(tr("Your prevention plan"))
                .font(.theoneHeading(20))
                .foregroundStyle(Theme.heading)
            Text(tr("Which check-ups matter depends on your age and on whether you are a woman or a man."))
                .font(.theone(15))
                .foregroundStyle(Theme.ink)
            Picker(tr("I am"), selection: $sex) {
                Text(tr("Woman")).tag("woman")
                Text(tr("Man")).tag("man")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("prevention.sex")
            Picker(tr("Year of birth"), selection: $birthYear) {
                ForEach((thisYear - 100)...(thisYear - 18), id: \.self) { year in
                    Text(verbatim: String(year)).tag(year)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 120)
            Button {
                Task { await save(["sex": sex, "birthYear": birthYear]) }
            } label: {
                Text(tr("Show my plan"))
                    .font(.theone(16, weight: .medium))
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(Theme.aqua))
            }
            .accessibilityIdentifier("prevention.save")
        }
        .glassCard()
        .padding(.horizontal, 20)
        .onAppear {
            if let year = plan.birthYear { birthYear = year }
            if let given = plan.sex { sex = given }
        }
    }

    private func itemCard(_ item: PreventionItem, plan: PreventionPlan) -> some View {
        let doctors = plan.doctors
            .filter { d in d.services.contains { item.services.contains($0) } }
            .filter { plan.country == nil || $0.country == plan.country }
            .prefix(3)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(PreventionText.title(item))
                    .font(.theone(16, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Spacer()
                statusChip(item)
            }
            Text(PreventionText.note(item))
                .font(.theone(13))
                .foregroundStyle(Theme.inkSoft)
            if let last = item.lastDone {
                Text(tr("Last done: %@", LabFormat.show(last)))
                    .font(.theone(12))
                    .foregroundStyle(Theme.inkFaint)
            }
            HStack(spacing: 10) {
                Button {
                    markDate = .now
                    marking = item
                } label: {
                    Label(tr("Done"), systemImage: "checkmark")
                        .font(.theone(14, weight: .medium))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Theme.aqua))
                }
                .accessibilityIdentifier("prevention.done.\(item.key)")
                if let due = item.nextDue, item.status != "due" {
                    Button {
                        remind(item, due: due)
                    } label: {
                        Label(reminded.contains(item.key) ? tr("Reminder set") : tr("Remind me"),
                              systemImage: reminded.contains(item.key) ? "bell.fill" : "bell")
                            .font(.theone(14))
                            .foregroundStyle(Theme.accentText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Capsule().stroke(Theme.aqua, lineWidth: 1))
                    }
                    .disabled(reminded.contains(item.key))
                }
            }
            if !doctors.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Recommended by TheONE"))
                        .font(.theone(11, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(Theme.accentText)
                    ForEach(Array(doctors)) { doctor in doctorLink(doctor, compact: true) }
                }
                .padding(.top, 4)
            }
        }
        .glassCard(padding: 16)
        .padding(.horizontal, 20)
    }

    private func statusChip(_ item: PreventionItem) -> some View {
        let (text, color): (String, Color) = switch item.status {
        case "due": (tr("Due now"), LabColors.off)
        case "soon": (tr("Due %@", LabFormat.show(item.nextDue ?? "")), LabColors.off)
        case "done": (tr("Done"), Theme.accentText)
        default: (tr("Next: %@", LabFormat.show(item.nextDue ?? "")), Theme.accentText)
        }
        return Text(text)
            .font(.theone(11, weight: .semibold))
            .foregroundStyle(color)
            .multilineTextAlignment(.trailing)
    }

    private func doctorsSection(_ plan: PreventionPlan) -> some View {
        let countries: [String] = ["DE", "AT", "CH", "AE"].sorted { a, _ in a == plan.country }
        return VStack(alignment: .leading, spacing: 14) {
            Text(tr("Longevity doctors recommended by TheONE"))
                .font(.theoneHeading(19))
                .foregroundStyle(Theme.heading)
                .padding(.horizontal, 20)
            ForEach(countries, id: \.self) { code in
                let doctors = plan.doctors.filter { $0.country == code }
                if !doctors.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(PreventionText.country(code).uppercased())
                            .font(.theone(12, weight: .medium))
                            .tracking(2)
                            .foregroundStyle(Theme.accentText)
                        ForEach(doctors) { doctor in doctorLink(doctor, compact: false) }
                    }
                    .glassCard(padding: 16)
                    .padding(.horizontal, 20)
                }
            }
        }
        .padding(.top, 10)
    }

    @ViewBuilder
    private func doctorLink(_ doctor: LongevityDoctor, compact: Bool) -> some View {
        if let url = URL(string: doctor.website) {
            Link(destination: url) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "cross.case")
                        .foregroundStyle(Theme.aqua)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(doctor.name)
                            .font(.theone(14, weight: .medium))
                            .foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.leading)
                        Text([doctor.doctor, Optional(doctor.city)].compactMap { $0 }.joined(separator: ", "))
                            .font(.theone(12))
                            .foregroundStyle(Theme.inkSoft)
                            .multilineTextAlignment(.leading)
                        if !compact {
                            Text(doctor.services.prefix(4).map(PreventionText.service).joined(separator: " · "))
                                .font(.theone(11))
                                .foregroundStyle(Theme.inkFaint)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.system(size: 12)).foregroundStyle(Theme.inkFaint)
                }
            }
            .accessibilityIdentifier("prevention.doctor")
        }
    }

    private func markSheet(_ item: PreventionItem) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(PreventionText.title(item))
                .font(.theoneHeading(20))
                .foregroundStyle(Theme.heading)
            DatePicker(tr("When was it?"), selection: $markDate, in: ...Date.now, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(Theme.aqua)
            Button {
                let day = markDate.formatted(.iso8601.year().month().day())
                marking = nil
                Task { await save(["key": item.key, "done": day]) }
            } label: {
                Text(tr("Save"))
                    .font(.theone(16, weight: .medium))
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(Theme.aqua))
            }
            .accessibilityIdentifier("prevention.saveDone")
        }
        .padding(24)
        .presentationDetents([.large])
    }

    private func remind(_ item: PreventionItem, due: String) {
        guard let date = LabFormat.date(due) else { return }
        let start = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: date) ?? date
        let json: [String: Any] = [
            "id": "prevention.\(item.key)",
            "kind": "task",
            "title": PreventionText.title(item),
            "notes": "TheONE PREVENTION",
            "startsAt": ISO8601DateFormatter().string(from: start),
            "allDay": true,
            "remindMinutesBefore": 0,
        ]
        guard let reminder = AgendaItem(json) else { return }
        Task {
            await DeviceCalendar.shared.write(reminder)
            reminded.insert(item.key)
        }
    }

    private func load() async {
        do {
            plan = try await APIClient.shared.send("/longevity/prevention")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save(_ body: [String: Any]) async {
        do {
            plan = try await APIClient.shared.send("/longevity/prevention", method: "PUT", body: body)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
