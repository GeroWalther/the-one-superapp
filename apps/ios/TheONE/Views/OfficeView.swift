import SwiftUI
import QuickLook

/// TheONE OFFICE: the member's diary, to do list and documents in one place,
/// kept by TheONE POWER AI like a personal secretary and mirrored to the
/// iPhone's own Calendar and Reminders.
struct OfficeView: View {
    enum Section: String, CaseIterable, Identifiable {
        case calendar, tasks, documents
        var id: String { rawValue }
        var title: String {
            switch self {
            case .calendar: tr("Appointments")
            case .tasks: tr("Tasks")
            case .documents: tr("Documents")
            }
        }
        var symbol: String {
            switch self {
            case .calendar: "calendar"
            case .tasks: "checklist"
            case .documents: "doc.text"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var section: Section = .calendar
    @State private var adding = false
    @State private var previewURL: URL?
    @State private var mailRequest: MailRequest?
    @State private var renaming: OfficeDocument?
    @State private var newName = ""
    @State private var attached: MailAttachment?
    @State private var talking = false
    /// Joana's own voice: she speaks as soon as TheONE OFFICE opens
    /// (owner, 2026-12-13).
    @State private var voice = SpeechController()
    @Environment(SessionStore.self) private var session
    @Environment(Greeter.self) private var greeter
    private var store = OfficeStore.shared
    private var documents = OfficeDocuments.shared


    /// What Joana says when the member comes into the office.
    private var joanaHello: String { Self.joanaHello(firstName: session.account?.firstName) }

    /// Also used at app start to have her voice ready before the office opens.
    static func joanaHello(firstName: String?) -> String {
        let name = firstName?.trimmingCharacters(in: .whitespaces) ?? ""
        return name.isEmpty ? tr("What can I do for you?") : tr("Hello %@, what can I do for you?", name)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header

                    // Three coloured boxes instead of a pale segmented
                    // control, so they are clearly visible (owner, 2026-12-12):
                    // the open one deep petrol, the others aqua.
                    HStack(spacing: 10) {
                        ForEach(Section.allCases) { item in
                            let selected = section == item
                            Button { withAnimation(.easeOut(duration: 0.15)) { section = item } } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: item.symbol)
                                        .font(.system(size: 18, weight: .regular))
                                    Text(item.title)
                                        .font(.theone(13.5, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .foregroundStyle(selected ? Theme.onAccent : Theme.petrolDeep)
                                .frame(maxWidth: .infinity, minHeight: 64)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(selected ? Theme.petrolDeep : Theme.aquaTint)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(selected ? Theme.petrolDeep : Theme.aqua.opacity(0.6), lineWidth: 1.2)
                                )
                                .shadow(color: Theme.petrolDeep.opacity(selected ? 0.25 : 0.08), radius: selected ? 6 : 3, y: 2)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("office.section.\(item.rawValue)")
                        }
                    }

                    switch section {
                    case .calendar: appointments
                    case .tasks: tasks
                    case .documents: documentList
                    }

                    // TheONE OFFICE itself at the foot of the page: Joana at
                    // her desk, her face from her portrait (owner, 2026-12-13).
                    Image("OfficeJoana")
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Theme.line, lineWidth: 1)
                        )
                        .shadow(color: Theme.petrolDeep.opacity(0.12), radius: 8, y: 3)
                        .padding(.top, 12)
                        .accessibilityLabel(tr("Joana at her desk in TheONE OFFICE"))
                }
                .padding(20)
            }
            .refreshable { await store.load() }
            .paperBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(tr("Close"))
                        .accessibilityIdentifier("office.close")
                }
                ToolbarItem(placement: .principal) {
                    Text(verbatim: "TheONE OFFICE")
                        .font(.theone(15, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(Theme.heading)
                }
                if #available(iOS 26, *) {
                    ToolbarItem(placement: .topBarTrailing) { addButton }
                        // No glass circle behind it: the button is its own shape.
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .topBarTrailing) { addButton }
                }
            }
        }
        .task {
            voice.speaker = "secretary"
            greeter.hush()
            voice.speak(joanaHello, respectSilentSwitch: true)
            documents.load()
            await store.load()
        }
        .onDisappear { voice.stopSpeaking() }
        .onChange(of: talking) { _, now in if now { voice.stopSpeaking() } }
        .fullScreenCover(isPresented: $talking) {
            AssistantView(secretary: true)
        }
        .sheet(isPresented: $adding) {
            AgendaEditor(kind: section == .tasks ? .task : .event)
        }
        .quickLookPreview($previewURL)
        .sheet(item: $mailRequest) { request in
            MailComposer(request: request) { _ in mailRequest = nil }
                .ignoresSafeArea()
        }
        .alert(tr("Rename"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(tr("Name"), text: $newName)
            Button(tr("Cancel"), role: .cancel) { renaming = nil }
            Button(tr("Save")) {
                if let renaming { documents.rename(renaming, to: newName) }
                renaming = nil
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Joana stands freely at the top, exactly like James on his page:
            // her face beside her name, role and what powers her; the box
            // with what she does comes separately below (owner, 2026-12-12).
            HStack(alignment: .center, spacing: 14) {
                Image("JoanaPortrait")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 68, height: 68)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Theme.aqua.opacity(0.55), lineWidth: 1.5))
                    .shadow(color: Theme.petrolDeep.opacity(0.18), radius: 6, y: 2)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "Joana")
                        .font(.theoneHeading(26))
                        .foregroundStyle(Theme.heading)
                    Text(tr("Your personal secretary"))
                        .font(.theone(15, weight: .medium))
                        .foregroundStyle(Theme.inkSoft)
                    Text(verbatim: "powered by TheONE POWER AI")
                        .font(.theone(11.5, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(Theme.petrolLight)
                        .padding(.top, 2)
                }
            }
            .accessibilityElement(children: .combine)

            VStack(alignment: .leading, spacing: 8) {
                Text(tr("YOUR OFFICE"))
                    .font(.theone(11.5, weight: .semibold))
                    .tracking(1.6)
                    .foregroundStyle(Theme.petrolLight)
                // The owner's words for what she does (2026-12-12).
                Text(tr("She makes calls and writes emails. Just say what you need. Appointments you make also appear in your iPhone calendar."))
                    .font(.theone(15, weight: .medium))
                    .foregroundStyle(Theme.heading)
                    .fixedSize(horizontal: false, vertical: true)
                Button { talking = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.checkmark")
                        Text(tr("Talk to Joana"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 4)
                .accessibilityIdentifier("office.talk")
            }
            .padding(16)
            .background(card)
        }
    }

    // MARK: - Appointments

    private var appointments: some View {
        let upcoming = store.events.filter { ($0.endsAt ?? $0.startsAt ?? .distantPast) >= Calendar.current.startOfDay(for: Date()) }
        let days = Dictionary(grouping: upcoming) { Calendar.current.startOfDay(for: $0.startsAt ?? Date()) }
        return VStack(alignment: .leading, spacing: 14) {
            if upcoming.isEmpty {
                empty(tr("No appointments yet. Tap + or ask Joana to put one in."))
            }
            ForEach(days.keys.sorted(), id: \.self) { day in
                VStack(alignment: .leading, spacing: 8) {
                    Text(dayTitle(day))
                        .font(.theone(12.5, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(Theme.petrolDeep)
                    ForEach(days[day] ?? []) { item in
                        eventRow(item)
                    }
                }
            }
        }
    }

    private func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return tr("Today") }
        if Calendar.current.isDateInTomorrow(day) { return tr("Tomorrow") }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private func eventRow(_ item: AgendaItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(item.allDay ? tr("All day") : (item.startsAt?.formatted(date: .omitted, time: .shortened) ?? ""))
                .font(.theone(13.5, weight: .semibold))
                .foregroundStyle(Theme.petrolDeep)
                .frame(width: 62, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.theone(15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                if let location = item.location {
                    Label(location, systemImage: "mappin.and.ellipse")
                        .font(.theone(12.5))
                        .foregroundStyle(Theme.inkSoft)
                }
                if let notes = item.notes {
                    Text(notes)
                        .font(.theone(12.5))
                        .foregroundStyle(Theme.inkFaint)
                        .lineLimit(3)
                }
            }
            Spacer(minLength: 0)
            Menu {
                Button(role: .destructive) { Task { await store.delete(item) } } label: {
                    Label(tr("Delete"), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(Theme.inkFaint)
                    .frame(width: 28, height: 28)
            }
        }
        .padding(14)
        .background(card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("office.event")
    }

    // MARK: - Tasks

    private var tasks: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.tasks.isEmpty {
                empty(tr("Nothing to do. Tap + or tell Joana what you must not forget."))
            }
            ForEach(store.tasks) { item in
                HStack(spacing: 12) {
                    Button {
                        Task { await store.setDone(item, !item.done) }
                    } label: {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(item.done ? Theme.petrolLight : Theme.inkFaint)
                    }
                    .accessibilityLabel(item.done ? tr("Done") : tr("Mark as done"))
                    .accessibilityIdentifier("office.task.toggle")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.theone(15, weight: .medium))
                            .foregroundStyle(item.done ? Theme.inkFaint : Theme.ink)
                            .strikethrough(item.done)
                        if let when = item.whenText {
                            Text(when)
                                .font(.theone(12.5))
                                .foregroundStyle(isOverdue(item) ? Color(red: 0.72, green: 0.25, blue: 0.22) : Theme.inkSoft)
                        }
                    }
                    Spacer(minLength: 0)
                    Menu {
                        Button(role: .destructive) { Task { await store.delete(item) } } label: {
                            Label(tr("Delete"), systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .foregroundStyle(Theme.inkFaint)
                            .frame(width: 28, height: 28)
                    }
                }
                .padding(14)
                .background(card)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("office.task")
            }
        }
    }

    private func isOverdue(_ item: AgendaItem) -> Bool {
        guard !item.done, let due = item.startsAt else { return false }
        return item.allDay ? due < Calendar.current.startOfDay(for: Date()) : due < Date()
    }

    // MARK: - Documents

    private var documentList: some View {
        VStack(alignment: .leading, spacing: 12) {
            AttachButton { attachment in
                attached = attachment
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "doc.viewfinder")
                    Text(tr("Scan document"))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .foregroundStyle(.white)
                .font(.theone(15, weight: .semibold))
                .background(PetrolFill())
            }

            Text(tr("Receipts and letters become a PDF, ready to send by email. They are kept only on your iPhone."))
                .font(.theone(12.5))
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)

            if documents.documents.isEmpty {
                empty(tr("No documents yet. Scan a receipt or a letter and it is kept here."))
            }

            ForEach(documents.documents) { document in
                HStack {
                    Button { previewURL = document.url } label: { DocumentRow(document: document) }
                    Spacer(minLength: 0)
                    Menu {
                        Button { email(document) } label: { Label(tr("Send by email"), systemImage: "envelope") }
                        ShareLink(item: document.url) { Label(tr("Share"), systemImage: "square.and.arrow.up") }
                        Button {
                            newName = document.name
                            renaming = document
                        } label: { Label(tr("Rename"), systemImage: "pencil") }
                        Button(role: .destructive) { documents.delete(document) } label: {
                            Label(tr("Delete"), systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .foregroundStyle(Theme.inkFaint)
                            .frame(width: 32, height: 32)
                    }
                    .accessibilityIdentifier("office.document.menu")
                }
                .padding(12)
                .background(card)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("office.document")
            }
        }
        // A fresh scan opens straight in Mail, ready to address.
        .onChange(of: attached) { _, attachment in
            guard let attachment else { return }
            attached = nil
            if MailComposer.isAvailable {
                mailRequest = MailRequest(turnID: UUID(), to: [], subject: attachment.fileName, body: "", attachments: [attachment])
            }
        }
    }

    private func email(_ document: OfficeDocument) {
        guard let attachment = documents.attachment(document) else { return }
        if MailComposer.isAvailable {
            mailRequest = MailRequest(turnID: UUID(), to: [], subject: document.name, body: "", attachments: [attachment])
        } else {
            previewURL = document.url
        }
    }

    // MARK: - Pieces

    private var card: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(.white.opacity(0.9))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }

    /// Adding by hand, top right: a round + in the deep petrol of the area
    /// circles on James's page, a fine white +, no glass circle behind it
    /// (owner, 2026-12-12: no gold, business-like).
    @ViewBuilder
    private var addButton: some View {
        if section != .documents {
            Button { adding = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.petrolDeep))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Add"))
            .accessibilityIdentifier("office.add")
        }
    }

    /// What to do when a list is empty. Where something can be added, the
    /// hint stands out in aqua with a petrol + and opens the form when
    /// tapped (owner, 2026-12-12: he had overlooked it).
    @ViewBuilder
    private func empty(_ text: String) -> some View {
        if section == .documents {
            Text(text)
                .font(.theone(14))
                .foregroundStyle(Theme.inkSoft)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(card)
        } else {
            Button { adding = true } label: {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .light))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Theme.petrolDeep))
                    Text(text)
                        .font(.theone(15, weight: .semibold))
                        .foregroundStyle(Theme.heading)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Theme.aquaTint)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.aqua, lineWidth: 1.5)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("office.emptyAdd")
        }
    }
}

/// Adds an appointment or a task by hand.
struct AgendaEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var kind: AgendaItem.Kind
    @State private var title = ""
    @State private var hasDate = true
    @State private var allDay = false
    @State private var start = AgendaEditor.nextHour()
    @State private var duration = 60
    @State private var location = ""
    @State private var notes = ""
    @State private var remind = 60
    @State private var saving = false
    private var store = OfficeStore.shared

    init(kind: AgendaItem.Kind) {
        _kind = State(initialValue: kind)
        _hasDate = State(initialValue: kind == .event)
        _remind = State(initialValue: kind == .event ? 60 : 0)
    }

    static func nextHour() -> Date {
        let now = Date()
        let hour = Calendar.current.dateInterval(of: .hour, for: now)?.end ?? now
        return hour
    }

    private let reminders: [(Int, String)] = [
        (-1, "None"), (0, "At the time"), (15, "15 minutes before"), (60, "1 hour before"),
        (120, "2 hours before"), (1440, "1 day before"),
    ]
    private let durations = [15, 30, 45, 60, 90, 120, 180, 240]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("", selection: $kind) {
                        Text(tr("Appointment")).tag(AgendaItem.Kind.event)
                        Text(tr("Task")).tag(AgendaItem.Kind.task)
                    }
                    .pickerStyle(.segmented)
                    TextField(tr("Title"), text: $title)
                        .accessibilityIdentifier("agenda.title")
                }

                Section {
                    if kind == .task {
                        Toggle(tr("Due date"), isOn: $hasDate.animation())
                    }
                    if kind == .event || hasDate {
                        Toggle(tr("All day"), isOn: $allDay)
                        DatePicker(
                            kind == .event ? tr("Starts") : tr("Due"),
                            selection: $start,
                            displayedComponents: allDay ? [.date] : [.date, .hourAndMinute]
                        )
                        if kind == .event && !allDay {
                            Picker(tr("Duration"), selection: $duration) {
                                ForEach(durations, id: \.self) { minutes in
                                    Text(minutes < 60 ? "\(minutes) min" : String(format: "%g h", Double(minutes) / 60)).tag(minutes)
                                }
                            }
                        }
                        Picker(tr("Reminder"), selection: $remind) {
                            ForEach(reminders, id: \.0) { Text(tr($0.1)).tag($0.0) }
                        }
                    }
                }

                Section {
                    if kind == .event {
                        TextField(tr("Location"), text: $location)
                    }
                    TextField(tr("Notes"), text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .scrollContentBackground(.hidden)
            .paperBackground()
            .navigationTitle(kind == .event ? tr("Appointment") : tr("Task"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(tr("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("Save")) { save() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || saving)
                        .accessibilityIdentifier("agenda.save")
                }
            }
        }
    }

    private func save() {
        saving = true
        let dated = kind == .event || hasDate
        let begin = allDay ? Calendar.current.startOfDay(for: start) : start
        Task {
            let ok = await store.add(
                kind: kind,
                title: title.trimmingCharacters(in: .whitespaces),
                startsAt: dated ? begin : nil,
                endsAt: kind == .event && !allDay ? begin.addingTimeInterval(TimeInterval(duration * 60)) : nil,
                allDay: dated && allDay,
                location: location,
                notes: notes,
                remindMinutesBefore: dated && remind >= 0 ? remind : nil
            )
            saving = false
            if ok { dismiss() }
        }
    }
}

/// What TheONE POWER AI put into TheONE OFFICE, shown under its reply.
struct AgendaCard: View {
    let item: AgendaItem

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.kind == .event ? "calendar.badge.checkmark" : "checklist")
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.petrolDeep))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.kind == .event ? tr("In your calendar") : tr("On your list"))
                    .font(.theone(11.5, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(Theme.petrolLight)
                Text(item.title)
                    .font(.theone(14.5, weight: .medium))
                    .foregroundStyle(Theme.ink)
                if let when = item.whenText {
                    Text(when)
                        .font(.theone(12.5))
                        .foregroundStyle(Theme.inkSoft)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: 320, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.panel)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line, lineWidth: 1))
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("agenda.card")
    }
}
