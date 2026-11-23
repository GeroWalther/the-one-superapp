import AVFoundation
import Contacts
import LiveKit
import Observation
import SwiftUI

// MARK: - Wire types

/// One TheONE CALL as the API describes it. Field names match exactly.
struct CallInfo: Decodable, Sendable, Equatable, Identifiable {
    let id: String
    let conversationId: String
    let status: String
    let counterpartName: String
    let incoming: Bool
    let createdAt: String
    let answeredAt: String?
}

/// What one side needs to join the call's audio.
struct CallPass: Decodable, Sendable, Equatable {
    let url: String
    let token: String
}

// MARK: - One call

/// Drives one call: asks TheONE to ring or to pick up, joins the audio,
/// follows the other side, and hangs up.
@MainActor
@Observable
final class CallSession {
    enum Phase: Equatable { case starting, ringing, connected, ended(String) }

    private(set) var phase: Phase = .starting
    private(set) var name: String
    private(set) var connectedAt: Date?
    var muted = false { didSet { Task { try? await room.localParticipant.setMicrophone(enabled: !muted) } } }
    var speaker = false { didSet { AudioManager.shared.audioSession.isSpeakerOutputPreferred = speaker } }

    private let room = Room()
    private var callId: String?
    private var watcher: Task<Void, Never>?

    init(name: String) {
        self.name = name
    }

    #if DEBUG
    /// For screenshots only: a call shown as connected, without any audio.
    static func preview(name: String) -> CallSession {
        let session = CallSession(name: name)
        session.phase = .connected
        session.connectedAt = Date(timeIntervalSinceNow: -83)
        return session
    }
    #endif

    private struct StartResponse: Decodable { let call: CallInfo; let pass: CallPass }
    private struct CallResponse: Decodable { let call: CallInfo }

    /// Rings the other person of `conversationId`.
    func call(conversationId: String) async {
        do {
            let response: StartResponse = try await APIClient.shared.send(
                "/calls", method: "POST", body: ["conversationId": conversationId]
            )
            callId = response.call.id
            name = response.call.counterpartName.isEmpty ? name : response.call.counterpartName
            phase = .ringing
            try await join(response.pass)
            watch()
        } catch {
            phase = .ended(Self.reason(for: error))
        }
    }

    /// Picks up `call`, which is ringing for this member.
    func answer(_ call: CallInfo) async {
        callId = call.id
        name = call.counterpartName
        do {
            let response: StartResponse = try await APIClient.shared.send("/calls/\(call.id)/accept", method: "POST")
            try await join(response.pass)
            phase = .connected
            connectedAt = .now
            watch()
        } catch {
            phase = .ended(tr("The call could not be connected."))
        }
    }

    func hangUp() async {
        watcher?.cancel()
        if let callId {
            _ = try? await APIClient.shared.sendRaw("/calls/\(callId)/end", method: "POST")
        }
        await room.disconnect()
        if case .ended = phase {} else { phase = .ended(tr("Call ended")) }
    }

    private func join(_ pass: CallPass) async throws {
        try await room.connect(url: pass.url, token: pass.token)
        try await room.localParticipant.setMicrophone(enabled: true)
    }

    /// Follows the call on TheONE: picked up, turned down, ended by the other side.
    private func watch() {
        watcher?.cancel()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard let self, let id = self.callId else { return }
                guard let response: CallResponse = try? await APIClient.shared.send("/calls/\(id)") else { continue }
                switch response.call.status {
                case "active":
                    if self.phase != .connected {
                        self.phase = .connected
                        self.connectedAt = .now
                    }
                case "declined":
                    await self.finish(tr("Declined"))
                case "missed":
                    await self.finish(tr("No answer"))
                case "ended":
                    await self.finish(tr("Call ended"))
                default:
                    break
                }
            }
        }
    }

    private func finish(_ reason: String) async {
        watcher?.cancel()
        await room.disconnect()
        phase = .ended(reason)
    }

    private static func reason(for error: Error) -> String {
        if case let APIError.server(message) = error, message.contains("busy") { return tr("Busy") }
        return (error as? APIError)?.errorDescription ?? tr("The call could not be connected.")
    }
}

// MARK: - The call screen

/// Full screen during a call: who, how long, mute, speaker, hang up.
struct CallScreen: View {
    let session: CallSession
    let onClose: () -> Void

    var body: some View {
        ZStack {
            CallBackground()
            VStack(spacing: 18) {
                Text(verbatim: "TheONE CALL")
                    .font(.theone(20, weight: .semibold))
                    .tracking(MemberLanguage.spacing(3))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.top, 40)
                Circle()
                    .fill(.white.opacity(0.14))
                    .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))
                    .frame(width: 120, height: 120)
                    .shadow(color: Vortex.abyss.opacity(0.3), radius: 12, y: 6)
                    .overlay(
                        Text(String(session.name.prefix(1)))
                            .font(.theone(48, weight: .light))
                            .foregroundStyle(.white)
                    )
                    .padding(.top, 30)
                Text(session.name)
                    .font(.theoneHeading(28))
                    .foregroundStyle(.white)
                status
                    .font(.theone(24, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.9))
                    .accessibilityIdentifier("call.status")
                Spacer()
                HStack(spacing: 40) {
                    round(session.muted ? "mic.slash.fill" : "mic.fill", label: tr("Mute"), on: session.muted) {
                        session.muted.toggle()
                    }
                    round("speaker.wave.2.fill", label: tr("Speaker"), on: session.speaker) {
                        session.speaker.toggle()
                    }
                }
                Button {
                    Task {
                        await session.hangUp()
                        onClose()
                    }
                } label: {
                    Image(systemName: "phone.down.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(.white)
                        .frame(width: 76, height: 76)
                        .background(Circle().fill(Color(red: 0.86, green: 0.25, blue: 0.25)))
                }
                .accessibilityLabel(tr("Hang up"))
                .accessibilityIdentifier("call.hangup")
                .padding(.top, 26)
                .padding(.bottom, 50)
            }
        }
        .onChange(of: session.phase) { _, phase in
            if case .ended = phase {
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    onClose()
                }
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch session.phase {
        case .starting: Text(tr("Connecting…"))
        case .ringing: Text(tr("Ringing…"))
        case .connected:
            if let start = session.connectedAt {
                Text(start, style: .timer)
            } else {
                Text(tr("Connected"))
            }
        case .ended(let reason): Text(reason)
        }
    }

    private func round(_ symbol: String, label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 24))
                    .foregroundStyle(on ? .white : CallPetrol.base)
                    .frame(width: 66, height: 66)
                    .background(
                        Circle()
                            .fill(on ? AnyShapeStyle(CallPetrol.bright) : AnyShapeStyle(Color.white.opacity(0.85)))
                            .overlay(Circle().stroke(Vortex.aqua700.opacity(0.15), lineWidth: 1))
                    )
                Text(label)
                    .font(.theone(12))
                    .foregroundStyle(Theme.inkSoft)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Incoming calls

/// Listens for calls ringing for the signed-in person while the app is open.
@MainActor
@Observable
final class IncomingCalls {
    var ringing: CallInfo?
    private var task: Task<Void, Never>?

    private struct Response: Decodable { let call: CallInfo? }

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                if let response: Response = try? await APIClient.shared.send("/calls/incoming"),
                   let self, self.ringing?.id != response.call?.id {
                    self.ringing = response.call
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        ringing = nil
    }

    func decline() async {
        guard let call = ringing else { return }
        ringing = nil
        _ = try? await APIClient.shared.sendRaw("/calls/\(call.id)/end", method: "POST")
    }
}

/// The screen of a call ringing for the member: accept or decline.
struct IncomingCallScreen: View {
    let call: CallInfo
    let onAccept: () -> Void
    let onDecline: () -> Void

    var body: some View {
        ZStack {
            CallBackground()
            VStack(spacing: 16) {
                Text(verbatim: "TheONE CALL")
                    .font(.theone(20, weight: .semibold))
                    .tracking(MemberLanguage.spacing(3))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.top, 60)
                Circle()
                    .fill(.white.opacity(0.14))
                    .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))
                    .frame(width: 120, height: 120)
                    .shadow(color: Vortex.abyss.opacity(0.3), radius: 12, y: 6)
                    .overlay(
                        Text(String(call.counterpartName.prefix(1)))
                            .font(.theone(48, weight: .light))
                            .foregroundStyle(.white)
                    )
                    .padding(.top, 30)
                Text(call.counterpartName)
                    .font(.theoneHeading(30))
                    .foregroundStyle(.white)
                Text(tr("is calling you"))
                    .font(.theone(22, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                HStack(spacing: 80) {
                    Button(action: onDecline) {
                        Image(systemName: "phone.down.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.white)
                            .frame(width: 76, height: 76)
                            .background(Circle().fill(Color(red: 0.86, green: 0.25, blue: 0.25)))
                    }
                    .accessibilityLabel(tr("Decline"))
                    .accessibilityIdentifier("call.decline")
                    Button(action: onAccept) {
                        Image(systemName: "phone.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.white)
                            .frame(width: 76, height: 76)
                            .background(Circle().fill(Color(red: 0.20, green: 0.70, blue: 0.40)))
                    }
                    .accessibilityLabel(tr("Accept"))
                    .accessibilityIdentifier("call.accept")
                }
                .padding(.bottom, 70)
            }
        }
    }
}

// MARK: - Contacts

/// Who from the address book has TheONE CALL; numbers are compared on
/// TheONE by a keyed hash and never stored.
@MainActor
@Observable
final class CallContacts {
    struct Person: Decodable, Identifiable, Hashable, Sendable {
        let number: String
        let id: String
        let displayName: String
    }

    private(set) var people: [Person] = []
    private(set) var denied = false
    private(set) var loading = false

    private struct Response: Decodable { let contacts: [Person] }

    func load() async {
        loading = true
        defer { loading = false }
        let store = CNContactStore()
        let granted = (try? await store.requestAccess(for: .contacts)) ?? false
        guard granted else {
            denied = true
            return
        }
        let numbers: [String] = await Task.detached {
            var found: [String] = []
            let request = CNContactFetchRequest(keysToFetch: [CNContactPhoneNumbersKey as CNKeyDescriptor])
            try? store.enumerateContacts(with: request) { contact, _ in
                found += contact.phoneNumbers.map(\.value.stringValue)
            }
            return Array(Set(found)).prefix(2000).map { $0 }
        }.value
        guard !numbers.isEmpty else { return }
        let country = Locale.current.region?.identifier ?? "DE"
        if let response: Response = try? await APIClient.shared.send(
            "/call/contacts", method: "POST", body: ["numbers": numbers, "country": country]
        ) {
            var seen = Set<String>()
            people = response.contacts.filter { seen.insert($0.id).inserted }.sorted { $0.displayName < $1.displayName }
        }
    }
}

/// The people from the address book on TheONE CALL; a tap opens the chat.
struct CallContactsView: View {
    let onOpen: (ConversationSummary) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var contacts = CallContacts()

    private struct OpenResponse: Decodable { let conversationId: String }

    var body: some View {
        NavigationStack {
            Group {
                if contacts.loading && contacts.people.isEmpty {
                    ProgressView().tint(Theme.aqua)
                } else if contacts.denied {
                    Text(tr("Allow TheONE CALL to see your contacts in Settings, so you find who is on TheONE CALL."))
                        .font(.theone(14))
                        .foregroundStyle(Theme.inkSoft)
                        .multilineTextAlignment(.center)
                        .padding(30)
                } else if contacts.people.isEmpty {
                    Text(tr("None of your contacts is on TheONE CALL yet."))
                        .font(.theone(14))
                        .foregroundStyle(Theme.inkSoft)
                        .multilineTextAlignment(.center)
                        .padding(30)
                } else {
                    List(contacts.people) { person in
                        Button {
                            Task { await open(person) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(person.displayName)
                                    .font(.theone(16, weight: .medium))
                                    .foregroundStyle(Theme.ink)
                                Text(person.number)
                                    .font(.theone(13))
                                    .foregroundStyle(Theme.inkFaint)
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .paperBackground()
            .navigationTitle(tr("Contacts"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(tr("Close"))
                }
            }
        }
        .task { await contacts.load() }
    }

    private func open(_ person: CallContacts.Person) async {
        guard let response: OpenResponse = try? await APIClient.shared.send(
            "/conversations", method: "POST", body: ["counterpartId": person.id]
        ) else { return }
        onOpen(ConversationSummary(
            id: response.conversationId, counterpartId: person.id, counterpartName: person.displayName,
            lastMessagePreview: "", lastMessageAt: "", unread: false
        ))
        dismiss()
    }
}

// MARK: - TheONE CALL's colours

/// Petrol for TheONE CALL: blue petrol, never green.
enum CallPetrol {
    static let deep = Color(red: 0.035, green: 0.196, blue: 0.251)    // #09324A-ish, top
    static let dark = Color(red: 0.055, green: 0.278, blue: 0.341)    // #0E4757
    static let base = Color(red: 0.086, green: 0.365, blue: 0.435)    // #165D6F
    static let mid = Color(red: 0.302, green: 0.537, blue: 0.604)     // #4D899A
    static let light = Color(red: 0.690, green: 0.796, blue: 0.827)   // #B0CBD3
    static let bright = Color(red: 0.137, green: 0.459, blue: 0.545)  // #23758B, buttons
}

// MARK: - TheONE CALL's ground

/// TheONE CALL's own background: deep petrol at the top that lightens to the
/// pale TheONE ground below, with soft flowing waves across it.
struct CallBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: CallPetrol.deep, location: 0),
                    .init(color: CallPetrol.dark, location: 0.2),
                    .init(color: CallPetrol.base, location: 0.4),
                    .init(color: CallPetrol.mid, location: 0.6),
                    .init(color: CallPetrol.light, location: 0.82),
                    .init(color: Color(red: 0.93, green: 0.95, blue: 0.96), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            // A soft glow from the upper right, so the petrol has depth.
            RadialGradient(
                colors: [Color.white.opacity(0.16), .clear],
                center: UnitPoint(x: 0.85, y: 0.08),
                startRadius: 0,
                endRadius: 320
            )
            Canvas { context, size in
                let w = size.width, h = size.height
                // Five waves, each a filled band with a fine bright edge.
                let waves: [(y: CGFloat, amp: CGFloat, phase: CGFloat, alpha: Double)] = [
                    (0.30, 0.040, 0.0, 0.10),
                    (0.40, 0.050, 0.9, 0.12),
                    (0.52, 0.045, 1.8, 0.14),
                    (0.64, 0.055, 2.6, 0.16),
                    (0.78, 0.040, 3.4, 0.18),
                ]
                for wave in waves {
                    var path = Path()
                    let base = wave.y * h
                    path.move(to: CGPoint(x: 0, y: base))
                    let steps = 48
                    for i in 0...steps {
                        let x = w * CGFloat(i) / CGFloat(steps)
                        let t = CGFloat(i) / CGFloat(steps) * .pi * 2
                        let y = base + sin(t + wave.phase) * wave.amp * h + sin(t * 0.5 + wave.phase) * wave.amp * 0.6 * h
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                    var band = path
                    band.addLine(to: CGPoint(x: w, y: h))
                    band.addLine(to: CGPoint(x: 0, y: h))
                    band.closeSubpath()
                    context.fill(band, with: .color(.white.opacity(wave.alpha * 0.35)))
                    context.stroke(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [.white.opacity(0), .white.opacity(wave.alpha * 2.4), .white.opacity(0)]),
                            startPoint: .zero,
                            endPoint: CGPoint(x: w, y: 0)
                        ),
                        lineWidth: 1.2
                    )
                }
            }
        }
        .ignoresSafeArea()
    }
}
