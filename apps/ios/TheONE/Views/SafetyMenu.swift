import SwiftUI

/// Report or block another member, from TheONE MATCH and from a chat.
///
/// Required by the App Store for any app where people can reach each other
/// (guideline 1.2). Reporting always blocks as well, so whoever reported never
/// has to see that person again while the TheONE team reviews it.
struct SafetyMenu: View {
    let accountId: String
    let name: String
    /// "match" or "chat": where the report was made.
    let context: String
    var conversationId: String? = nil
    /// Called once the other member is blocked, to leave their card or chat.
    var onBlocked: () -> Void = {}
    /// A quiet line of text instead of the toolbar icon.
    var showsText = false

    @State private var confirmBlock = false
    @State private var choosingReason = false
    @State private var working = false
    @State private var confirmation: String?
    @State private var failure: String?

    var body: some View {
        Menu {
            Button(role: .destructive) { choosingReason = true } label: {
                Label(tr("Report %@", name), systemImage: "exclamationmark.bubble")
            }
            Button(role: .destructive) { confirmBlock = true } label: {
                Label(tr("Block %@", name), systemImage: "hand.raised")
            }
        } label: {
            if showsText {
                Label(tr("Report or block"), systemImage: "hand.raised")
                    .font(.theone(13))
                    .foregroundStyle(Theme.inkFaint)
            } else {
                Image(systemName: working ? "hourglass" : "ellipsis.circle")
            }
        }
        .disabled(working)
        .accessibilityLabel(tr("Report or block"))
        .accessibilityIdentifier("safety.menu")
        .confirmationDialog(
            tr("Block %@?", name),
            isPresented: $confirmBlock,
            titleVisibility: .visible
        ) {
            Button(tr("Block"), role: .destructive) { Task { await block() } }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            Text(tr("You will no longer be shown to each other in TheONE MATCH and can no longer write to each other."))
        }
        // Each dialog on its own view: SwiftUI can drop one of two dialogs
        // attached to the same view.
        .background(Color.clear.confirmationDialog(
            tr("Why are you reporting %@?", name),
            isPresented: $choosingReason,
            titleVisibility: .visible
        ) {
            ForEach(ReportReason.allCases) { reason in
                Button(reason.label) { Task { await report(reason) } }
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            Text(tr("The TheONE team reviews every report within 24 hours. %@ will also be blocked for you.", name))
        })
        .background(Color.clear.alert(
            confirmation ?? "",
            isPresented: Binding(
                get: { confirmation != nil },
                set: {
                    guard !$0 else { return }
                    confirmation = nil
                    // Leave the card or chat only once the alert is gone:
                    // dismissing while it is still closing would close the
                    // whole screen it was presented from instead.
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        onBlocked()
                    }
                }
            )
        ) {
            Button(tr("OK")) {}
        })
        .background(Color.clear.alert(
            failure ?? "",
            isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
        ) {
            Button(tr("OK")) {}
        })
    }

    private func block() async {
        working = true
        defer { working = false }
        do {
            try await APIClient.shared.sendRaw(
                "/safety/block", method: "POST", body: ["accountId": accountId]
            )
            confirmation = tr("%@ is blocked.", name)
        } catch {
            failure = (error as? APIError)?.errorDescription ?? tr("Something went wrong. Please try again.")
        }
    }

    private func report(_ reason: ReportReason) async {
        working = true
        defer { working = false }
        var body: [String: Any] = [
            "accountId": accountId, "context": context, "reason": reason.rawValue,
        ]
        if let conversationId { body["conversationId"] = conversationId }
        do {
            try await APIClient.shared.sendRaw("/safety/report", method: "POST", body: body)
            confirmation = tr("Thank you. The TheONE team will review your report within 24 hours. %@ is blocked for you.", name)
        } catch {
            failure = (error as? APIError)?.errorDescription ?? tr("Something went wrong. Please try again.")
        }
    }
}

enum ReportReason: String, CaseIterable, Identifiable {
    case harassment, inappropriate, fake_profile, spam, underage, other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .harassment: tr("Harassment or insults")
        case .inappropriate: tr("Inappropriate content or photos")
        case .fake_profile: tr("Fake profile")
        case .spam: tr("Spam or advertising")
        case .underage: tr("Possibly under 18")
        case .other: tr("Another reason")
        }
    }
}

/// The members this account has blocked, with a way to lift each block.
struct BlockedMembersView: View {
    private struct Blocked: Decodable, Identifiable {
        let id: String
        let name: String
    }
    private struct Response: Decodable { let blocked: [Blocked] }

    @State private var blocked: [Blocked] = []
    @State private var loading = true

    var body: some View {
        Group {
            if loading && blocked.isEmpty {
                ProgressView().tint(Theme.aqua)
            } else if blocked.isEmpty {
                Text(tr("You have not blocked anyone."))
                    .font(.theone(15))
                    .foregroundStyle(Theme.inkSoft)
            } else {
                List(blocked) { member in
                    HStack {
                        Text(member.name)
                            .font(.theone(15))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Button(tr("Unblock")) { Task { await unblock(member) } }
                            .font(.theone(14, weight: .medium))
                            .foregroundStyle(Theme.accentText)
                            .buttonStyle(.borderless)
                    }
                    .listRowBackground(Theme.panel.opacity(0.85))
                }
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .paperBackground()
        .navigationTitle(tr("Blocked members"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        if let response: Response = try? await APIClient.shared.send("/safety/block") {
            blocked = response.blocked
        }
        loading = false
    }

    private func unblock(_ member: Blocked) async {
        if (try? await APIClient.shared.sendRaw(
            "/safety/block", method: "DELETE", body: ["accountId": member.id]
        )) != nil {
            blocked.removeAll { $0.id == member.id }
        }
    }
}
