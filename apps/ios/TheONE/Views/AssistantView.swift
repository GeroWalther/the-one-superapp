import SwiftUI

/// Drives one assistant conversation, consuming the server's SSE stream.
@MainActor
@Observable
final class AssistantModel {
    var turns: [AssistantTurn] = []
    var draft = ""
    var isStreaming = false
    var error: String?
    var speakReplies = true
    /// An area James opened, for the view to show once he has finished.
    var pendingOpen: AppArea?
    /// A contract, letter or other document waiting to go with the next message.
    var document: ChatDocument?
    /// The iPhone is reading a document's text.
    var readingDocument = false

    private var threadId: String?

    func send(speech: SpeechController, opening: String? = nil, mode: String? = nil) async {
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let attached = document
        // A document on its own is a request to look at it.
        let message = typed.isEmpty && attached != nil ? tr("Please look at this document.") : typed
        guard !message.isEmpty, !isStreaming, !readingDocument else { return }

        draft = ""
        document = nil
        error = nil
        speech.stopSpeaking()

        // The greeting stays at the top of the conversation it opened.
        if turns.isEmpty, threadId == nil, let opening {
            turns.append(AssistantTurn(role: .assistant, text: opening))
        }
        var asked = AssistantTurn(role: .user, text: message)
        asked.document = attached
        turns.append(asked)
        turns.append(AssistantTurn(role: .assistant, text: ""))
        let replyIndex = turns.count - 1
        isStreaming = true
        defer { isStreaming = false }

        // An SSE response cannot be replayed halfway through, so the token is
        // refreshed up front rather than relying on the usual 401 retry.
        await APIClient.shared.prepareForStreaming()

        guard let request = await APIClient.shared.assistantRequest(
            message: message,
            threadId: threadId,
            // Only a new conversation carries the greeting; an ongoing one
            // already has it on the server.
            opening: threadId == nil ? opening : nil,
            mode: threadId == nil ? mode : nil,
            document: attached
        ) else {
            error = APIError.unauthorized.errorDescription
            return
        }

        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)

            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                let status = (response as? HTTPURLResponse)?.statusCode
                error = status == 503
                    ? APIError.notConfigured.errorDescription
                    : status == 413
                        ? tr("This document is too long. Please send the pages that matter most.")
                        : APIError.server(tr("The assistant is unavailable.")).errorDescription
                turns.removeSubrange(replyIndex...)
                return
            }

            for try await line in bytes.lines {
                guard line.hasPrefix("data: ") else { continue }
                let payload = String(line.dropFirst(6))

                guard let data = payload.data(using: .utf8),
                      let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let type = event["type"] as? String
                else { continue }

                switch type {
                case "thread":
                    threadId = event["threadId"] as? String

                case "text":
                    if let text = event["text"] as? String {
                        turns[replyIndex].runningTool = nil
                        turns[replyIndex].text += text
                    }

                case "tool":
                    // Naming the running tool is the difference between a long
                    // pause and visible progress.
                    turns[replyIndex].runningTool = event["name"] as? String

                case "email":
                    // The email arrives as a card; the reply text says it is ready.
                    if let payload = event["draft"] as? [String: Any],
                       let draft = EmailDraft(payload) {
                        turns[replyIndex].email = draft
                    }

                case "plan":
                    // One sentence, everything arranged: the plan as a card.
                    if let object = event["plan"], let plan = AssistantPlan.from(object) {
                        turns[replyIndex].plan = plan
                    }

                case "agenda":
                    // Into TheONE OFFICE and onto the iPhone's calendar.
                    if let item = AgendaItem(event["item"]) {
                        turns[replyIndex].agenda.append(item)
                        OfficeStore.shared.received(item)
                    }

                case "agenda_removed":
                    if let id = event["id"] as? String {
                        OfficeStore.shared.removed(id)
                    }

                case "open":
                    // James opens an area of TheONE: a button under the reply,
                    // and the area itself once the reply is complete.
                    if let raw = event["area"] as? String, let area = AppArea(rawValue: raw) {
                        turns[replyIndex].open = area
                    }

                case "done":
                    turns[replyIndex].runningTool = nil
                    if let area = turns[replyIndex].open { pendingOpen = area }
                    if speakReplies {
                        speech.speak(turns[replyIndex].text)
                    }

                case "error":
                    let code = event["code"] as? String
                    error = code == "assistant_not_configured"
                        ? APIError.notConfigured.errorDescription
                        : code == "refused"
                            ? tr("I can't help with that one.")
                            : tr("Something went wrong. Please try again.")
                    if turns[replyIndex].text.isEmpty {
                        turns.removeSubrange(replyIndex...)
                    }

                default:
                    break
                }
            }
        } catch {
            if turns.indices.contains(replyIndex), turns[replyIndex].text.isEmpty {
                turns.removeSubrange(replyIndex...)
            }
            self.error = APIError.network.errorDescription
        }
    }

    /// A scanned document or file the member added to an email.
    func attach(_ attachment: MailAttachment, to turnID: UUID) {
        guard let index = turns.firstIndex(where: { $0.id == turnID }) else { return }
        turns[index].email?.attachments.append(attachment)
    }

    func detach(_ attachmentID: UUID, from turnID: UUID) {
        guard let index = turns.firstIndex(where: { $0.id == turnID }) else { return }
        turns[index].email?.attachments.removeAll { $0.id == attachmentID }
    }

    /// The member sent the email from the Mail sheet.
    func markSent(_ turnID: UUID) {
        guard let index = turns.firstIndex(where: { $0.id == turnID }),
              var email = turns[index].email
        else { return }
        email.sent = true
        turns[index].email = email
        let name = email.toName ?? email.toEmail ?? ""
        turns.append(AssistantTurn(
            role: .assistant,
            text: name.isEmpty
                ? tr("Your email is on its way.")
                : String(format: tr("Your email to %@ is on its way."), name)
        ))
    }

    /// The member's one tap: the plan goes to every partner at once.
    func confirmPlan(_ turnID: UUID) async {
        guard let index = turns.firstIndex(where: { $0.id == turnID }),
              let plan = turns[index].plan, !plan.isSent, !turns[index].planSending
        else { return }
        turns[index].planSending = true
        struct Response: Decodable { let plan: AssistantPlan }
        do {
            let response: Response = try await APIClient.shared.send("/plans/\(plan.id)/confirm", method: "POST")
            if let i = turns.firstIndex(where: { $0.id == turnID }) {
                turns[i].plan = response.plan
                turns[i].planSending = false
            }
        } catch {
            if let i = turns.firstIndex(where: { $0.id == turnID }) { turns[i].planSending = false }
            self.error = (error as? APIError)?.errorDescription ?? tr("Something went wrong. Please try again.")
        }
    }

    /// Reads a document's text on the iPhone, for the next message.
    func attach(document read: @escaping () async throws -> ChatDocument) async {
        readingDocument = true
        error = nil
        defer { readingDocument = false }
        do {
            document = try await read()
        } catch {
            self.error = tr("There is no text in this document that TheONE POWER AI can read. Please scan it again in good light.")
        }
    }

    func reset() {
        turns = []
        threadId = nil
        error = nil
    }
}

struct AssistantView: View {
    @Environment(SessionStore.self) private var session
    @Environment(Greeter.self) private var greeter
    @State private var model = AssistantModel()
    @State private var speech = SpeechController()
    @State private var showSkin = false
    @State private var showSkinHistory = false
    /// The area of TheONE James opened, shown over the conversation.
    @State private var areaCover: AppArea?
    @Environment(\.selectArea) private var selectArea
    @State private var mailRequest: MailRequest?
    @State private var mailFallback: MailRequest?
    /// Giving TheONE POWER AI a contract or letter: scan, a PDF, or one kept in TheONE OFFICE.
    @State private var scanningDocument = false
    @State private var importingDocument = false
    @State private var choosingKeptDocument = false
    @FocusState private var composerFocused: Bool
    @Environment(\.dismiss) private var dismiss

    /// TheONE OFFICE's personal secretary: the same TheONE POWER AI, in the
    /// office, set to the diary, tasks, letters and emails.
    var secretary = false

    /// Where this conversation sends its messages from.
    private var mode: String? { secretary ? "office" : (greeter.wishMode ? "wish" : nil) }
    /// The start screen's greeting opens only the TheONE POWER AI conversation.
    private var opening: String? { secretary ? nil : greeter.text }

    var body: some View {
        NavigationStack {
            conversation
        }
        // Speech is recognised only on the iPhone itself; where it cannot be
        // for this language, nothing was recorded and the member types.
        .alert(tr("Please type here"), isPresented: $speech.onDeviceUnavailable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(tr("So that what you say stays private, this iPhone listens only on the device itself, and it cannot do that in this language. Please type your message."))
        }
        .onChange(of: speech.transcript) { _, new in
            if speech.isListening { model.draft = new }
        }
        .task {
            if secretary { speech.speaker = "secretary" }
            if !secretary, let message = greeter.pendingTalk {
                greeter.pendingTalk = nil
                discuss(message)
            }
        }
        .onChange(of: model.pendingOpen) { _, area in
            guard let area else { return }
            model.pendingOpen = nil
            open(area)
        }
        .fullScreenCover(item: $areaCover) { area in
            areaView(area)
                .environment(\.closeToHome) { areaCover = nil }
        }
        .fullScreenCover(isPresented: $scanningDocument) {
            DocumentScanner { pages in
                scanningDocument = false
                guard !pages.isEmpty else { return }
                Task { await model.attach { try await DocumentReader.read(images: pages, name: tr("Scanned document")) } }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $importingDocument, allowedContentTypes: [.pdf]) { result in
            guard case .success(let url) = result else { return }
            readPDF(url, scoped: true)
        }
        .sheet(isPresented: $choosingKeptDocument) {
            KeptDocumentPicker { document in
                choosingKeptDocument = false
                if let document { readPDF(document.url, scoped: false) }
            }
        }
        .modifier(AssistantSheets(
            showSkin: $showSkin,
            showSkinHistory: $showSkinHistory,
            mailRequest: $mailRequest,
            mailFallback: $mailFallback,
            onSkinDone: { discuss(tr("I have just done my TheONE SKIN SCAN. What do you recommend for me?")) },
            onSent: { model.markSent($0) }
        ))
    }

    @ViewBuilder
    private var conversation: some View {
        if secretary {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .accessibilityLabel(tr("Close"))
                            .accessibilityIdentifier("secretary.close")
                    }
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 0) {
                            Text(verbatim: "Joana")
                                .font(.theone(15, weight: .semibold))
                                .foregroundStyle(Theme.heading)
                            Text(verbatim: "TheONE OFFICE")
                                .font(.theone(10.5, weight: .medium))
                                .tracking(1.2)
                                .foregroundStyle(Theme.petrolLight)
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Toggle("Speak replies", isOn: $model.speakReplies)
                            Button("Clear conversation") {
                                speech.stopSpeaking()
                                model.reset()
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
        } else {
            content
            .navigationTitle("Assistant")
            .homeButton()
            .navigationBarTitleDisplayMode(.inline)
            .brandedNavigationBar()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        // The bar at the bottom is not shown with James, so
                        // the other areas are one tap away here.
                        Section {
                            ForEach([AppArea.marketplace, .match, .office, .messages, .profile]) { area in
                                Button {
                                    if selectArea?(area) != true { open(area) }
                                } label: {
                                    Label { Text(verbatim: area.title) } icon: { Image(systemName: area.symbol) }
                                }
                                .accessibilityIdentifier("assistant.area.\(area.rawValue)")
                            }
                        }
                        Button {
                            showSkin = true
                        } label: {
                            Label { Text(verbatim: "TheONE SKIN SCAN") } icon: { Image(systemName: "face.smiling") }
                        }
                        Button {
                            showSkinHistory = true
                        } label: {
                            Label(tr("TheONE SKIN SCAN: my results"), systemImage: "chart.line.uptrend.xyaxis")
                        }
                        Toggle("Speak replies", isOn: $model.speakReplies)
                        Button("Clear conversation") {
                            speech.stopSpeaking()
                            model.reset()
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityIdentifier("assistant.menu")
                }
            }
        }
    }

    private var content: some View {
            VStack(spacing: 0) {
                transcript

                if let error = model.error {
                    Text(error)
                        .font(.theone(13))
                        .foregroundStyle(Color(red: 0.95, green: 0.45, blue: 0.45))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18)
                        .padding(.bottom, 6)
                }

                composer
            }
            .paperBackground()
    }

    /// The member asks for changes in their own words; the composer is
    /// prefilled so they only add what to change.
    private func changeEmail() {
        greeter.stop()
        speech.stopSpeaking()
        model.draft = tr("Please change the email: ")
        composerFocused = true
    }

    /// Opens the email in the Mail sheet. Without an address, the name is
    /// looked up in the member's contacts first; without a mail account, the
    /// default mail app or a copyable text takes over.
    private func openEmail(_ turn: AssistantTurn) {
        guard let email = turn.email else { return }
        speech.stopSpeaking()
        Task {
            var address = email.toEmail
            if address == nil, let name = email.toName {
                address = await ContactsLookup.email(for: name)
            }
            let request = MailRequest(
                turnID: turn.id,
                to: address.map { [$0] } ?? [],
                subject: email.subject,
                body: email.body,
                attachments: email.attachments
            )
            if MailComposer.isAvailable {
                mailRequest = request
            } else if request.attachments.isEmpty, let url = request.mailtoURL, await UIApplication.shared.open(url) {
                return
            } else {
                mailFallback = request
            }
        }
    }

    /// Back in the conversation after a scan: the member's own words open the
    /// talk, and the assistant reads the results with its skin tool.
    /// Opens an area of TheONE over the conversation; the skin scan has its
    /// own cover already.
    private func open(_ area: AppArea) {
        if area == .skinScan {
            showSkin = true
        } else {
            areaCover = area
        }
    }

    /// What each area shows when James opens it. A scan or TheONE AGE ends
    /// back here, where James talks it through.
    @ViewBuilder
    private func areaView(_ area: AppArea) -> some View {
        switch area {
        case .office: OfficeView()
        case .skinScan: EmptyView()
        case .bodyScan:
            BodyScanView {
                areaCover = nil
                discuss(tr("I have just done my TheONE BODY SCAN. What do you recommend for me?"))
            }
        case .age:
            AgeCover { words in
                areaCover = nil
                discuss(words)
            }
        case .marketplace: SelectionView()
        case .match: MatchView()
        case .longevity: SelectionView(area: .longevity)
        case .health: SelectionView(area: .health)
        case .hotels: SelectionView(area: .hotels)
        case .travel: SelectionView(area: .travel)
        case .realEstate: SelectionView(area: .realestate)
        case .premium: SelectionView(area: .premium)
        case .sos: SOSView()
        case .messages: MessagesView()
        case .profile: ProfileView()
        }
    }

    /// Reads a PDF's text on the iPhone for the next message.
    private func readPDF(_ url: URL, scoped: Bool) {
        Task {
            await model.attach {
                // A file from Files is copied first: the permission to read it
                // ends with this call, the reading does not.
                guard scoped else { return try await DocumentReader.read(pdf: url) }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
                try? FileManager.default.removeItem(at: copy)
                try FileManager.default.copyItem(at: url, to: copy)
                defer { try? FileManager.default.removeItem(at: copy) }
                return try await DocumentReader.read(pdf: copy)
            }
        }
    }

    private func discuss(_ message: String) {
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            speech.stopListening()
            greeter.stop()
            model.draft = message
            await model.send(speech: speech, opening: opening, mode: mode)
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if model.turns.isEmpty { intro }

                    ForEach(model.turns) { turn in
                        TurnBubble(
                            turn: turn,
                            onChangeEmail: changeEmail,
                            onOpenEmail: { openEmail(turn) },
                            onAttach: { model.attach($0, to: turn.id) },
                            onDetach: { model.detach($0, from: turn.id) },
                            onConfirmPlan: { Task { await model.confirmPlan(turn.id) } },
                            onOpenArea: { open($0) }
                        )
                        .id(turn.id)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 18)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.turns.last?.text) { _, _ in
                if let last = model.turns.last {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var intro: some View {
        if secretary { secretaryIntro } else { assistantIntro }
    }

    /// The secretary introduces herself, with what she does and a few things to say.
    private var secretaryIntro: some View {
        VStack(alignment: .leading, spacing: 12) {
            nameBlock("Joana", role: tr("Your personal secretary"), portrait: "JoanaPortrait")
            Text(tr("Appointments, reminders, letters and emails: just tell me what needs doing. Everything goes into TheONE OFFICE and your iPhone calendar."))
                .font(.theone(14))
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                ForEach([
                    "Put a dentist appointment in for tomorrow at 10.",
                    "Remind me on Friday to collect the receipts for the tax adviser.",
                    "What is on this week?",
                    "Write to my landlord that the heating is not working.",
                ], id: \.self) { example in
                    Button {
                        model.draft = tr(example)
                    } label: {
                        Text(tr(example))
                            .font(.theone(13.5))
                            .foregroundStyle(Theme.accentText)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Theme.aqua.opacity(0.10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(Theme.aqua.opacity(0.25), lineWidth: 1)
                                    )
                            )
                    }
                    .accessibilityIdentifier("secretary.example")
                }
            }
            .padding(.top, 6)
        }
        .padding(.bottom, 10)
    }

    /// Who the member is talking to: a portrait, the name, the role, and
    /// what powers it.
    private func nameBlock(_ name: String, role: String, portrait: String? = nil) -> some View {
        HStack(alignment: .center, spacing: 14) {
            // James's face, from TheONE's own photo of the man with the app
            // (owner, 2026-12-12); "powered by TheONE POWER AI" stays beside
            // it, so it is always clear James is TheONE's AI assistant.
            if let portrait {
                Image(portrait)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 68, height: 68)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Theme.aqua.opacity(0.55), lineWidth: 1.5))
                    .shadow(color: Theme.petrolDeep.opacity(0.18), radius: 6, y: 2)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: name)
                    .font(.theoneHeading(26))
                    .foregroundStyle(Theme.heading)
                Text(role)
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
        .accessibilityIdentifier("assistant.name")
    }

    private var assistantIntro: some View {
        VStack(alignment: .leading, spacing: 12) {
            nameBlock("James", role: tr("Your personal assistant"), portrait: "JamesPortrait")

            if let words = greeter.text {
                // The greeting from the start screen, as the assistant's
                // opening line: the member's answer continues from it.
                TurnBubble(turn: AssistantTurn(role: .assistant, text: words))
                    .accessibilityIdentifier("assistant.greeting")
            } else {
                Text("I know TheONE's verified business partners and what you told us when you applied. Tell me what you need, or just describe the problem.")
                    .font(.theone(14))
                    .foregroundStyle(Theme.inkSoft)
            }

            areas

            VStack(alignment: .leading, spacing: 8) {
                ForEach([
                    "My teeth have been hurting for a week.",
                    "Find me a longevity clinic near Zurich.",
                    "I need somewhere quiet to work for a month.",
                ], id: \.self) { example in
                    Button {
                        model.draft = tr(example)
                    } label: {
                        Text(tr(example))
                            .font(.theone(13.5))
                            .foregroundStyle(Theme.accentText)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Theme.aqua.opacity(0.10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(Theme.aqua.opacity(0.25), lineWidth: 1)
                                    )
                            )
                    }
                }
            }
            .padding(.top, 6)
        }
        .padding(.bottom, 10)
    }

    /// Every area of TheONE, right under James's greeting: tap one, or just
    /// tell James what you need and he opens it.
    private var areas: some View {
        // TheONE PREMIUM, the paying premium partners, right after TheONE
        // HEALTH (owner, 2026-12-12).
        let list: [AppArea] = [.longevity, .health, .premium, .office, .marketplace, .match, .skinScan, .bodyScan, .age, .hotels, .travel, .realEstate]
            .filter { $0 != .match || session.account?.role != "partner" }
        return VStack(alignment: .leading, spacing: 10) {
            // Not upper-cased: TheONE is always written exactly like this.
            Text(tr("Everything in TheONE"))
                .font(.theone(13, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Theme.petrolLight)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(list) { area in
                    Button { open(area) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: area.symbol)
                                .font(.system(size: 14, weight: .light))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Theme.petrolDeep))
                            Text(verbatim: area.title)
                                .font(.theone(12.5, weight: .semibold))
                                .foregroundStyle(Theme.heading)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(.white.opacity(0.9))
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.line, lineWidth: 1))
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("assistant.area.\(area.rawValue)")
                }
            }
        }
        .padding(.top, 6)
    }

    private var composer: some View {
        VStack(spacing: 10) {
            if model.readingDocument {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(Theme.aqua)
                    Text(tr("Reading the document…"))
                        .font(.theone(13))
                        .foregroundStyle(Theme.accentText)
                    Spacer(minLength: 0)
                }
                .accessibilityIdentifier("assistant.document.reading")
            } else if let document = model.document {
                DocumentChip(name: document.name, pages: document.pages) { model.document = nil }
            }
            composerRow
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    private var hasSomethingToSend: Bool {
        !model.draft.trimmingCharacters(in: .whitespaces).isEmpty || model.document != nil
    }

    private var composerRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Menu {
                if DocumentScanner.isAvailable {
                    Button { scanningDocument = true } label: {
                        Label(tr("Scan a contract or letter"), systemImage: "doc.viewfinder")
                    }
                }
                Button { importingDocument = true } label: {
                    Label(tr("Choose a PDF"), systemImage: "doc.richtext")
                }
                Button { choosingKeptDocument = true } label: {
                    Label(tr("From TheONE OFFICE"), systemImage: "folder")
                }
                #if DEBUG
                if let path = ProcessInfo.processInfo.environment["THEONE_TEST_PDF"] {
                    Button("Test PDF") { readPDF(URL(fileURLWithPath: path), scoped: false) }
                        .accessibilityIdentifier("assistant.attach.test")
                }
                #endif
            } label: {
                Image(systemName: "paperclip")
                    .font(.system(size: 19))
                    .foregroundStyle(Theme.inkSoft)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.paperSoft))
            }
            .simultaneousGesture(TapGesture().onEnded { speech.stopListening() })
            .accessibilityLabel(tr("Add a document"))
            .accessibilityIdentifier("assistant.attach")

            Button {
                speech.stopListening()
                showSkin = true
            } label: {
                Image(systemName: "face.smiling")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.inkSoft)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.paperSoft))
            }
            .accessibilityLabel(Text(verbatim: "TheONE SKIN SCAN"))
            .accessibilityIdentifier("assistant.skin")

            Button {
                if speech.isListening {
                    speech.stopListening()
                } else {
                    greeter.stop()
                    // Permission is requested here rather than when the tab
                    // opens: a microphone prompt before the member has shown
                    // any interest in talking reads as intrusive, and it lands
                    // on top of the screen they were trying to read.
                    Task {
                        await speech.requestPermissionsIfNeeded()
                        if !speech.permissionDenied { speech.startListening() }
                    }
                }
            } label: {
                Image(systemName: speech.isListening ? "waveform.circle.fill" : "mic")
                    .font(.system(size: 20))
                    .foregroundStyle(speech.isListening ? Theme.aqua : Theme.inkSoft)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.paperSoft))
            }
            .accessibilityLabel(tr(speech.isListening ? "Stop dictation" : "Dictate"))

            TextField("Message", text: $model.draft, axis: .vertical)
                .accessibilityIdentifier("assistant.input")
                .focused($composerFocused)
                .lineLimit(1...5)
                .font(.theone(16))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Theme.paperSoft)
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(Theme.line, lineWidth: 1)
                        )
                )

            Button {
                speech.stopListening()
                greeter.stop()
                Task {
                    await model.send(
                        speech: speech,
                        opening: opening,
                        mode: mode
                    )
                }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.aqua))
            }
            .disabled(model.isStreaming || model.readingDocument || !hasSomethingToSend)
            .opacity(hasSomethingToSend ? 1 : 0.5)
            .accessibilityLabel("Send")
            .accessibilityIdentifier("assistant.send")
        }
    }
}

private struct TurnBubble: View {
    let turn: AssistantTurn
    var onChangeEmail: () -> Void = {}
    var onOpenEmail: () -> Void = {}
    var onAttach: (MailAttachment) -> Void = { _ in }
    var onDetach: (UUID) -> Void = { _ in }
    var onConfirmPlan: () -> Void = {}
    var onOpenArea: (AppArea) -> Void = { _ in }

    var body: some View {
        VStack(alignment: turn.role == .user ? .trailing : .leading, spacing: 6) {
            if let tool = turn.runningTool {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini).tint(Theme.aqua)
                    Text(tr(label(for: tool)))
                        .font(.theone(12))
                        .foregroundStyle(Theme.accentText)
                }
            }

            if let document = turn.document {
                DocumentChip(name: document.name, pages: document.pages)
                    .frame(maxWidth: 300, alignment: .trailing)
            }

            if !turn.text.isEmpty {
                // The assistant sometimes marks a name in **bold**; shown as
                // bold rather than as stars.
                Text(
                    (try? AttributedString(
                        markdown: turn.text,
                        options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                    )) ?? AttributedString(turn.text)
                )
                    .font(.theone(15.5))
                    .foregroundStyle(turn.role == .user ? Theme.onAccent : Theme.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(turn.role == .user
                                  ? AnyShapeStyle(Theme.aquaSoft)
                                  : AnyShapeStyle(Theme.paperSoft))
                    )
                    .frame(maxWidth: 300, alignment: turn.role == .user ? .trailing : .leading)
            }

            if let email = turn.email {
                EmailDraftCard(draft: email, onChange: onChangeEmail, onOpen: onOpenEmail, onAttach: onAttach, onDetach: onDetach)
            }

            ForEach(turn.agenda) { item in
                AgendaCard(item: item)
            }

            if let plan = turn.plan {
                PlanCard(plan: plan, sending: turn.planSending, onConfirm: onConfirmPlan)
            }

            if let area = turn.open {
                Button { onOpenArea(area) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: area.symbol)
                            .font(.system(size: 15, weight: .light))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Theme.petrolDeep))
                        Text(verbatim: area.title)
                            .font(.theone(14, weight: .semibold))
                            .tracking(0.3)
                            .foregroundStyle(Theme.heading)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.accentText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: 300)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(.white.opacity(0.9))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.line, lineWidth: 1))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("assistant.open.\(area.rawValue)")
            }
        }
        .frame(maxWidth: .infinity, alignment: turn.role == .user ? .trailing : .leading)
    }

    private func label(for tool: String) -> String {
        switch tool {
        case "search_partners": "Searching business partners…"
        case "get_partner_details": "Checking details…"
        case "get_member_profile": "Reading your profile…"
        case "request_appointment": "Sending your request…"
        case "save_partner": "Saving…"
        case "draft_email": "Writing your email…"
        case "search_selection": "Choosing the best for you…"
        case "propose_plan": "Putting your plan together…"
        case "confirm_plan": "Sending your plan…"
        case "add_to_calendar": "Putting it in your calendar…"
        case "get_calendar": "Looking at your calendar…"
        case "update_calendar_item": "Updating your calendar…"
        case "open_in_app": "Opening…"
        case "get_messages": "Reading your messages…"
        case "send_reply": "Sending…"
        case "get_match": "Looking at TheONE MATCH…"
        case "get_weather": "Checking the weather…"
        case "update_profile": "Updating your profile…"
        case "legal_research": "Checking the law…"
        case "remember": "Making a note…"
        default: "Working…"
        }
    }
}

/// The covers and sheets a conversation can open: TheONE SKIN SCAN, its
/// results, and the Mail sheet for an email TheONE POWER AI wrote.
private struct AssistantSheets: ViewModifier {
    @Binding var showSkin: Bool
    @Binding var showSkinHistory: Bool
    @Binding var mailRequest: MailRequest?
    @Binding var mailFallback: MailRequest?
    let onSkinDone: () -> Void
    let onSent: (UUID) -> Void

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $showSkin) {
                SkinScanView { _ in
                    showSkin = false
                    onSkinDone()
                }
            }
            .sheet(item: $mailRequest) { request in
                MailComposer(request: request) { sent in
                    mailRequest = nil
                    if sent { onSent(request.turnID) }
                }
                .ignoresSafeArea()
            }
            .sheet(item: $mailFallback) { request in
                MailFallbackSheet(request: request)
            }
            .sheet(isPresented: $showSkinHistory) {
                SkinHistoryView {
                    showSkinHistory = false
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        showSkin = true
                    }
                }
            }
    }
}

/// TheONE AGE opened by James: its own model, loaded when it appears.
private struct AgeCover: View {
    let onDiscuss: (String) -> Void
    @State private var model = TheONEAgeModel()

    var body: some View {
        TheONEAgeView(model: model, onDiscuss: onDiscuss)
            .task { await model.load() }
    }
}
