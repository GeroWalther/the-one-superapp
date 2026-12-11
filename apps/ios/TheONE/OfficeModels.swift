import Foundation
import EventKit
import Observation

/// One entry in TheONE OFFICE: an appointment or a task, as the server keeps it.
struct AgendaItem: Identifiable, Sendable, Hashable {
    enum Kind: String, Sendable { case event, task }

    let id: String
    var kind: Kind
    var title: String
    var notes: String?
    var location: String?
    var startsAt: Date?
    var endsAt: Date?
    var allDay: Bool
    var timeZone: String
    var remindMinutesBefore: Int?
    var done: Bool
    var source: String

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain = ISO8601DateFormatter()

    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return iso.date(from: text) ?? isoPlain.date(from: text)
    }

    static func string(_ date: Date) -> String { iso.string(from: date) }

    init?(_ json: Any?) {
        guard let json = json as? [String: Any],
              let id = json["id"] as? String,
              let kind = (json["kind"] as? String).flatMap(Kind.init(rawValue:)),
              let title = json["title"] as? String
        else { return nil }
        self.id = id
        self.kind = kind
        self.title = title
        notes = json["notes"] as? String
        location = json["location"] as? String
        startsAt = Self.date(json["startsAt"])
        endsAt = Self.date(json["endsAt"])
        allDay = json["allDay"] as? Bool ?? false
        timeZone = json["timeZone"] as? String ?? TimeZone.current.identifier
        remindMinutesBefore = json["remindMinutesBefore"] as? Int
        done = json["done"] as? Bool ?? false
        source = json["source"] as? String ?? "member"
    }

    /// "Do., 11. Dez., 10:00" in the phone's language.
    var whenText: String? {
        guard let startsAt else { return nil }
        let style = Date.FormatStyle(date: .abbreviated, time: allDay ? .omitted : .shortened)
            .weekday(.abbreviated)
        return startsAt.formatted(style)
    }
}

/// TheONE OFFICE's diary and to do list. Everything it holds is also written
/// to the iPhone's own calendar and reminders, so the member sees it there too.
@MainActor
@Observable
final class OfficeStore {
    static let shared = OfficeStore()

    var items: [AgendaItem] = []
    var isLoading = false
    var error: String?

    var events: [AgendaItem] {
        items.filter { $0.kind == .event }.sorted { ($0.startsAt ?? .distantFuture) < ($1.startsAt ?? .distantFuture) }
    }

    var tasks: [AgendaItem] {
        items.filter { $0.kind == .task }.sorted {
            if $0.done != $1.done { return !$0.done }
            return ($0.startsAt ?? .distantFuture) < ($1.startsAt ?? .distantFuture)
        }
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await APIClient.shared.sendRaw("/agenda")
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            items = ((json?["items"] as? [Any]) ?? []).compactMap(AgendaItem.init)
            error = nil
            await DeviceCalendar.shared.sync(items)
        } catch {
            self.error = error.localizedDescription
        }
    }

    @discardableResult
    func add(
        kind: AgendaItem.Kind,
        title: String,
        startsAt: Date?,
        endsAt: Date?,
        allDay: Bool,
        location: String?,
        notes: String?,
        remindMinutesBefore: Int?
    ) async -> Bool {
        await create(
            kind: kind, title: title, startsAt: startsAt, endsAt: endsAt, allDay: allDay,
            location: location, notes: notes, remindMinutesBefore: remindMinutesBefore
        ) != nil
    }

    /// Adds an item and hands it back, so the caller can keep its id.
    func create(
        kind: AgendaItem.Kind,
        title: String,
        startsAt: Date?,
        endsAt: Date?,
        allDay: Bool,
        location: String?,
        notes: String?,
        remindMinutesBefore: Int?
    ) async -> AgendaItem? {
        var body: [String: Any] = [
            "kind": kind.rawValue,
            "title": title,
            "allDay": allDay,
            "timeZone": TimeZone.current.identifier,
        ]
        if let startsAt { body["startsAt"] = AgendaItem.string(startsAt) }
        if let endsAt { body["endsAt"] = AgendaItem.string(endsAt) }
        if let location, !location.isEmpty { body["location"] = location }
        if let notes, !notes.isEmpty { body["notes"] = notes }
        body["remindMinutesBefore"] = remindMinutesBefore ?? NSNull()
        do {
            let data = try await APIClient.shared.sendRaw("/agenda", method: "POST", body: body)
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            if let item = AgendaItem(json?["item"]) {
                received(item)
                return item
            }
        } catch {
            self.error = error.localizedDescription
        }
        return nil
    }

    func setDone(_ item: AgendaItem, _ done: Bool) async {
        if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].done = done }
        do {
            let data = try await APIClient.shared.sendRaw("/agenda/\(item.id)", method: "PATCH", body: ["done": done])
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            if let updated = AgendaItem(json?["item"]) { received(updated) }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func delete(_ item: AgendaItem) async {
        items.removeAll { $0.id == item.id }
        DeviceCalendar.shared.remove(item.id)
        _ = try? await APIClient.shared.sendRaw("/agenda/\(item.id)", method: "DELETE")
    }

    /// An item added or changed here or by TheONE POWER AI: kept in the list
    /// and written to the iPhone.
    func received(_ item: AgendaItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else {
            items.append(item)
        }
        Task { await DeviceCalendar.shared.write(item) }
    }

    func removed(_ id: String) {
        items.removeAll { $0.id == id }
        DeviceCalendar.shared.remove(id)
    }
}

/// Writes TheONE OFFICE into the iPhone's Calendar and Reminders apps, each
/// in a list called "TheONE". Asked for once; when the member says no,
/// TheONE OFFICE simply keeps everything on its own.
@MainActor
final class DeviceCalendar {
    static let shared = DeviceCalendar()

    private let store = EKEventStore()
    private let defaults = UserDefaults.standard
    private static let linksKey = "office.deviceLinks"
    private static let eventCalendarKey = "office.eventCalendar"
    private static let reminderListKey = "office.reminderList"

    /// TheONE's id → the iPhone's own identifier for the same entry.
    private var links: [String: String] {
        get { defaults.dictionary(forKey: Self.linksKey) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Self.linksKey) }
    }

    private func access(to type: EKEntityType) async -> Bool {
        switch EKEventStore.authorizationStatus(for: type) {
        case .fullAccess: return true
        case .notDetermined:
            do {
                return type == .event
                    ? try await store.requestFullAccessToEvents()
                    : try await store.requestFullAccessToReminders()
            } catch {
                return false
            }
        default: return false
        }
    }

    /// The "TheONE" calendar or reminder list, made the first time.
    private func calendar(for type: EKEntityType) -> EKCalendar? {
        let key = type == .event ? Self.eventCalendarKey : Self.reminderListKey
        if let id = defaults.string(forKey: key), let existing = store.calendar(withIdentifier: id) {
            return existing
        }
        let fallback = type == .event ? store.defaultCalendarForNewEvents : store.defaultCalendarForNewReminders()
        guard let source = fallback?.source else { return fallback }
        let calendar = EKCalendar(for: type, eventStore: store)
        calendar.title = "TheONE"
        calendar.source = source
        calendar.cgColor = CGColor(red: 0.10, green: 0.38, blue: 0.42, alpha: 1)
        do {
            try store.saveCalendar(calendar, commit: true)
            defaults.set(calendar.calendarIdentifier, forKey: key)
            return calendar
        } catch {
            return fallback
        }
    }

    func sync(_ items: [AgendaItem]) async {
        for item in items { await write(item) }
    }

    func write(_ item: AgendaItem) async {
        if item.kind == .event {
            await writeEvent(item)
        } else {
            await writeReminder(item)
        }
    }

    private func writeEvent(_ item: AgendaItem) async {
        guard let start = item.startsAt, await access(to: .event) else { return }
        let event = links[item.id].flatMap { store.event(withIdentifier: $0) }
            ?? EKEvent(eventStore: store)
        if event.calendar == nil {
            guard let calendar = calendar(for: .event) else { return }
            event.calendar = calendar
        }
        event.title = item.title
        event.location = item.location
        event.notes = item.notes
        event.isAllDay = item.allDay
        event.timeZone = item.allDay ? nil : TimeZone(identifier: item.timeZone)
        event.startDate = start
        event.endDate = item.endsAt ?? start.addingTimeInterval(item.allDay ? 86_400 : 3_600)
        event.alarms = item.remindMinutesBefore.map { [EKAlarm(relativeOffset: TimeInterval(-$0 * 60))] }
        do {
            try store.save(event, span: .thisEvent, commit: true)
            links[item.id] = event.eventIdentifier
        } catch {
            print("[office] event not saved:", error)
        }
    }

    private func writeReminder(_ item: AgendaItem) async {
        guard await access(to: .reminder) else { return }
        let reminder = links[item.id].flatMap { store.calendarItem(withIdentifier: $0) as? EKReminder }
            ?? EKReminder(eventStore: store)
        if reminder.calendar == nil {
            guard let list = calendar(for: .reminder) else { return }
            reminder.calendar = list
        }
        reminder.title = item.title
        reminder.notes = item.notes
        reminder.location = item.location
        reminder.isCompleted = item.done
        if let due = item.startsAt {
            var units: Set<Calendar.Component> = [.year, .month, .day]
            if !item.allDay { units.formUnion([.hour, .minute]) }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: item.timeZone) ?? .current
            reminder.dueDateComponents = calendar.dateComponents(units, from: due)
            reminder.alarms = item.remindMinutesBefore.map {
                [EKAlarm(absoluteDate: due.addingTimeInterval(TimeInterval(-$0 * 60)))]
            }
        } else {
            reminder.dueDateComponents = nil
            reminder.alarms = nil
        }
        do {
            try store.save(reminder, commit: true)
            links[item.id] = reminder.calendarItemIdentifier
        } catch {
            print("[office] reminder not saved:", error)
        }
    }

    func remove(_ id: String) {
        guard let link = links[id] else { return }
        if let event = store.event(withIdentifier: link) {
            try? store.remove(event, span: .thisEvent, commit: true)
        } else if let reminder = store.calendarItem(withIdentifier: link) as? EKReminder {
            try? store.remove(reminder, commit: true)
        }
        links[id] = nil
    }
}
