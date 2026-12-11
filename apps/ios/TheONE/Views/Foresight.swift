import SwiftUI

/// One thing TheONE POWER AI offers before the member asks.
struct ForesightItem: Decodable, Sendable, Hashable, Identifiable {
    let section: String
    let text: String
    /// What the member would say to TheONE POWER AI to make it happen.
    let prompt: String
    var id: String { section + text }
}

/// TheONE POWER AI thinks ahead, in every section. One fetch a day serves the
/// start screen and every area, each showing what concerns it.
@MainActor
@Observable
final class ForesightModel {
    static let shared = ForesightModel()

    private(set) var items: [ForesightItem] = []
    private var loadedDay: String?

    private struct Response: Decodable { let items: [ForesightItem] }

    func load(force: Bool = false) async {
        let day = Date().formatted(.iso8601.year().month().day())
        guard force || loadedDay != day else { return }
        let language = MemberLanguage.tag.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "en"
        if let response: Response = try? await APIClient.shared.send("/foresight?language=\(language)") {
            items = response.items
            loadedDay = day
        }
    }

    func items(for section: String) -> [ForesightItem] { items.filter { $0.section == section } }
}

/// On the start screen: what TheONE POWER AI has thought of for today.
struct ForesightCard: View {
    let model: ForesightModel
    let onTap: (ForesightItem) -> Void

    var body: some View {
        if !model.items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .semibold))
                    Text(tr("TheONE POWER AI thinks ahead"))
                        .font(.theone(12, weight: .semibold))
                        .tracking(MemberLanguage.spacing(1.5))
                }
                .foregroundStyle(Color(red: 0.80, green: 0.91, blue: 0.92))

                ForEach(model.items.prefix(3)) { item in
                    Button { onTap(item) } label: {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: "TheONE \(item.section)")
                                    .font(.theone(10.5, weight: .semibold))
                                    .tracking(1)
                                    .foregroundStyle(Color(red: 0.62, green: 0.90, blue: 0.93))
                                Text(item.text)
                                    .font(.theone(14.5))
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.7))
                                .padding(.top, 14)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.09)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("foresight.item")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(colors: [Vortex.aqua700, Color(hex: 0x0E4A52), Vortex.abyss], startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .accessibilityIdentifier("home.foresight")
        }
    }
}

/// In an area: what TheONE POWER AI has thought of for this area, if anything.
struct ForesightLine: View {
    let section: String
    @Environment(Greeter.self) private var greeter
    private let model = ForesightModel.shared

    var body: some View {
        if let item = model.items(for: section).first {
            Button { greeter.talk(item.prompt) } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.accentText)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("TheONE POWER AI thinks ahead"))
                            .font(.theone(10.5, weight: .semibold))
                            .tracking(1)
                            .foregroundStyle(Theme.accentText)
                        Text(item.text)
                            .font(.theone(14.5))
                            .foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Theme.aquaTint)
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Vortex.aqua700.opacity(0.18), lineWidth: 1))
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("foresight.line")
            .task { await model.load() }
        } else {
            Color.clear.frame(height: 0).task { await model.load() }
        }
    }
}

extension Area {
    /// The section name TheONE POWER AI uses when it thinks ahead for this area.
    var foresightSection: String {
        switch self {
        case .selection: "MARKETPLACE"
        case .longevity: "LONGEVITY"
        case .health: "HEALTH"
        case .hotels: "LIFESTYLE"
        case .travel: "TRAVEL"
        case .realestate: "REAL ESTATE"
        }
    }
}

// MARK: - The days TheONE POWER AI keeps in mind

struct ImportantDay: Codable, Sendable, Hashable, Identifiable {
    var label: String
    /// "MM-DD" every year, or "YYYY-MM-DD" once.
    var date: String
    var id: String { label + date }
}

struct ImportantDatesView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var days: [Editable] = []
    @State private var saving = false
    @State private var error: String?

    struct Editable: Identifiable {
        let id = UUID()
        var label: String
        var date: Date
        var everyYear: Bool
    }

    private struct Response: Codable { let dates: [ImportantDay] }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach($days) { $day in
                        VStack(alignment: .leading) {
                            TextField(tr("For example: our anniversary"), text: $day.label)
                            DatePicker(tr("Date"), selection: $day.date, displayedComponents: .date)
                            Toggle(tr("Every year"), isOn: $day.everyYear)
                        }
                    }
                    .onDelete { days.remove(atOffsets: $0) }
                    if days.count < 12 {
                        Button(tr("Add a day")) { days.append(Editable(label: "", date: .now, everyYear: true)) }
                    }
                } footer: {
                    Text(tr("TheONE POWER AI keeps these days in mind and offers what you need in good time."))
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(tr("Important days"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Save")) { Task { await save() } }.disabled(saving)
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard let response: Response = try? await APIClient.shared.send("/me/dates") else { return }
        days = response.dates.compactMap { day in
            let everyYear = day.date.count == 5
            let full = everyYear ? "\(Calendar.current.component(.year, from: .now))-\(day.date)" : day.date
            guard let date = Self.parser.date(from: full) else { return nil }
            return Editable(label: day.label, date: date, everyYear: everyYear)
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let list = days.filter { !$0.label.trimmingCharacters(in: .whitespaces).isEmpty }.map { day -> [String: String] in
            let full = Self.parser.string(from: day.date)
            return ["label": day.label, "date": day.everyYear ? String(full.dropFirst(5)) : full]
        }
        do {
            let _: Response = try await APIClient.shared.send("/me/dates", method: "PUT", body: ["dates": list])
            await ForesightModel.shared.load(force: true)
            dismiss()
        } catch {
            self.error = tr("Something went wrong. Please try again.")
        }
    }

    private static let parser: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}
