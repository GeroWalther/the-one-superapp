import SwiftUI

struct MessagesView: View {
    /// TheONE CALL for a free account: the same chats, with contacts and calls.
    var callMode = false

    @Environment(SessionStore.self) private var session
    @State private var conversations: [ConversationSummary] = []
    @State private var isLoading = true
    @State private var error: String?
    @State private var path: [ConversationSummary] = []
    @State private var showContacts = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if isLoading && conversations.isEmpty {
                    ProgressView().tint(Theme.aqua)
                } else if conversations.isEmpty {
                    VStack(spacing: 10) {
                        Text("No conversations yet")
                            .font(.theoneHeading(17))
                            .foregroundStyle(Theme.heading)
                        Text("Message a business partner from their page, or let the assistant put you in touch.")
                            .font(.theone(14))
                            .foregroundStyle(Theme.inkSoft)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(conversations) { conversation in
                                NavigationLink(value: conversation) {
                                    row(conversation)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .paperBackground()
            .navigationTitle(callMode ? Text(verbatim: "TheONE CALL") : Text("Messages"))
            .homeButton()
            .brandedNavigationBar()
            .toolbar {
                // Everyone in the address book who is on TheONE CALL.
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showContacts = true } label: { Image(systemName: "person.crop.circle.badge.plus") }
                        .accessibilityLabel(tr("Contacts"))
                        .accessibilityIdentifier("call.contacts")
                }
                if callMode {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Button(tr("Sign out"), role: .destructive) { Task { await session.signOut() } }
                        } label: { Image(systemName: "person") }
                    }
                }
            }
            .sheet(isPresented: $showContacts) {
                CallContactsView { conversation in
                    Task {
                        try? await Task.sleep(for: .milliseconds(400))
                        path.append(conversation)
                    }
                }
            }
            .navigationDestination(for: ConversationSummary.self) { conversation in
                ConversationView(
                    conversationId: conversation.id,
                    title: conversation.counterpartName
                )
            }
            .refreshable { await load() }
        }
        .task {
            // Fresh conversations and messages appear without pulling down.
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(8))
            }
        }
    }

    private func row(_ conversation: ConversationSummary) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Theme.aqua.opacity(0.18))
                .frame(width: 40, height: 40)
                .overlay(
                    Text(String(conversation.counterpartName.prefix(1)))
                        .font(.theone(15, weight: .semibold))
                        .foregroundStyle(Theme.accentText)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(conversation.counterpartName)
                    .font(.theone(15.5, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text(conversation.lastMessagePreview.isEmpty
                     ? tr("No messages yet")
                     : conversation.lastMessagePreview)
                    .font(.theone(13))
                    .foregroundStyle(Theme.inkFaint)
                    .lineLimit(1)
            }

            Spacer()

            if conversation.unread {
                Circle().fill(Theme.aqua).frame(width: 8, height: 8)
            }
        }
        .glassCard(padding: 14)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let response: ConversationsResponse = try await APIClient.shared.send("/conversations")
            conversations = response.conversations
        } catch {
            self.error = (error as? APIError)?.errorDescription
        }
    }

    private struct ConversationsResponse: Decodable {
        let conversations: [ConversationSummary]
    }
}

struct ConversationView: View {
    let conversationId: String
    let title: String

    @State private var messages: [ChatMessage] = []
    @State private var draft = ""
    @State private var isSending = false
    /// Translated messages the member chose to see in the original.
    @State private var showingOriginal: Set<String> = []
    /// A TheONE CALL started from this conversation.
    @State private var call: ActiveCall?

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(messages) { message in
                            bubble(message).id(message.id)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }

            HStack(spacing: 10) {
                TextField("Message", text: $draft, axis: .vertical)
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
                    Task { await send() }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(Theme.aqua))
                }
                .disabled(isSending || draft.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(draft.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
                .accessibilityLabel("Send")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
        }
        .paperBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    let session = CallSession(name: title)
                    call = ActiveCall(session: session)
                    Task { await session.call(conversationId: conversationId) }
                } label: { Image(systemName: "phone") }
                .accessibilityLabel(tr("Call"))
                .accessibilityIdentifier("chat.call")
            }
        }
        .fullScreenCover(item: $call) { active in
            CallScreen(session: active.session) { call = nil }
        }
        .task {
            // Live: replies appear while the conversation is open, already
            // in the member's language.
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(6))
            }
        }
    }

    private func bubble(_ message: ChatMessage) -> some View {
        HStack {
            if message.mine { Spacer(minLength: 50) }
            VStack(alignment: .leading, spacing: 6) {
                Text(shownText(message))
                    .font(.theone(15.5))
                    .foregroundStyle(message.mine ? Theme.onAccent : Theme.ink)
                if message.translation != nil {
                    // The live interpreter's mark, and the way back to the original.
                    Button {
                        if showingOriginal.contains(message.id) {
                            showingOriginal.remove(message.id)
                        } else {
                            showingOriginal.insert(message.id)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "globe")
                            Text(showingOriginal.contains(message.id)
                                 ? tr("Show translation")
                                 : tr("Translated by POWER AI from %@ · Original", Self.languageName(message.language)))
                        }
                        .font(.theone(11.5))
                        .foregroundStyle(Theme.accentText)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("chat.translated")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(message.mine
                          ? AnyShapeStyle(Theme.aquaSoft)
                          : AnyShapeStyle(Theme.paperSoft))
            )
            if !message.mine { Spacer(minLength: 50) }
        }
    }

    private func shownText(_ message: ChatMessage) -> String {
        guard let translation = message.translation, !showingOriginal.contains(message.id) else { return message.body }
        return translation
    }

    /// "Deutsch", "日本語"… the source language named in the member's language.
    private static func languageName(_ code: String?) -> String {
        guard let code else { return "" }
        return Locale(identifier: MemberLanguage.tag).localizedString(forLanguageCode: code) ?? code
    }

    private func load() async {
        do {
            // The member's language: the other side's words come back in it.
            let lang = MemberLanguage.tag.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(["-"])) ?? "en"
            let response: MessagesResponse = try await APIClient.shared.send(
                "/conversations/\(conversationId)/messages?lang=\(lang)"
            )
            if response.messages != messages { messages = response.messages }
        } catch {
            // A failed load leaves the thread empty rather than showing a
            // half-state; the send box still works.
        }
    }

    private func send() async {
        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }

        isSending = true
        defer { isSending = false }
        draft = ""

        do {
            let response: SendResponse = try await APIClient.shared.send(
                "/conversations/\(conversationId)/messages",
                method: "POST",
                body: ["body": body]
            )
            messages.append(response.message)
        } catch {
            draft = body // hand the text back rather than losing it
        }
    }

    private struct MessagesResponse: Decodable { let messages: [ChatMessage] }
    private struct SendResponse: Decodable { let message: ChatMessage }
}
