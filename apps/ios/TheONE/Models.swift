import Foundation

/// Wire types for TheONE's API. Field names match the JSON exactly, so there is
/// no mapping layer to fall out of sync with the server.

struct Account: Codable, Identifiable, Sendable {
    let id: String
    let role: String
    let username: String
    let email: String
    let displayName: String
    let firstName: String
    let locale: String
    let status: String
    let successfulReferrals: Int
    let freeMonthsGranted: Int
}

struct AuthResponse: Codable, Sendable {
    let accessToken: String
    let refreshToken: String
    let account: Account
}

struct PartnerSummary: Codable, Identifiable, Sendable, Hashable {
    let id: String
    let name: String
    let category: String
    let focusArea: String
    let city: String
    let country: String
    let description: String
    let images: [String]
    let saved: Bool
}

struct PartnerDetail: Codable, Identifiable, Sendable {
    let id: String
    let name: String
    let category: String
    let focusArea: String
    let city: String
    let country: String
    let description: String
    let images: [String]
    let saved: Bool
    let targetClientele: String?
    let street: String?
    let postalCode: String?
    let website: String?
    let contactEmail: String
    let contactPhone: String
    let accountId: String
}

struct ConversationSummary: Codable, Identifiable, Sendable, Hashable {
    let id: String
    let counterpartId: String
    let counterpartName: String
    let lastMessagePreview: String
    let lastMessageAt: String
    let unread: Bool
}

struct ChatMessage: Codable, Identifiable, Sendable, Hashable {
    let id: String
    let senderId: String
    let body: String
    let mine: Bool
    let createdAt: String
    /// The live interpreter: the message in the reader's language, when it
    /// was written in another.
    var translation: String? = nil
    /// The language it was written in (ISO 639-1), when translated.
    var language: String? = nil
}

/// One turn in the assistant transcript. Not a wire type — the streaming
/// endpoint sends deltas, and this is what the view accumulates them into.
struct AssistantTurn: Identifiable, Sendable, Hashable {
    let id = UUID()
    var role: Role
    var text: String
    /// The tool currently running, shown while the model works.
    var runningTool: String?
    /// An email the assistant wrote in this turn, shown as a card under the text.
    var email: EmailDraft?
    /// A plan POWER AI put together in this turn, shown as a card.
    var plan: AssistantPlan?
    /// The plan's one tap is on its way.
    var planSending = false
    /// What TheONE POWER AI put into TheONE OFFICE in this turn.
    var agenda: [AgendaItem] = []
    /// An area of TheONE James opened in this turn, with a button to reopen it.
    var open: AppArea?
    /// A contract, letter or other document the member sent with this message.
    var document: ChatDocument?

    enum Role: Sendable, Hashable { case user, assistant }
}

/// An email POWER AI wrote for the member. The member reviews and sends it
/// from their own mail account; the app never sends it on its own.
struct EmailDraft: Sendable, Hashable {
    var toName: String?
    var toEmail: String?
    var subject: String
    var body: String
    var sent = false
    /// Scanned documents, photos or files the member added to the email.
    var attachments: [MailAttachment] = []

    init?(_ event: [String: Any]) {
        guard let subject = event["subject"] as? String, !subject.isEmpty,
              let body = event["body"] as? String, !body.isEmpty
        else { return nil }
        self.subject = subject
        self.body = body
        toName = (event["toName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        toEmail = (event["toEmail"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Who the card is addressed to, as the member reads it.
    var recipientLine: String {
        switch (toName, toEmail) {
        case let (name?, email?): "\(name) <\(email)>"
        case let (name?, nil): name
        case let (nil, email?): email
        default: ""
        }
    }
}

/// A failure worth showing the member, separated from noise worth logging.
enum APIError: LocalizedError, Sendable {
    case unauthorized
    case paymentRequired
    case inactive
    case notConfigured
    case server(String)
    case network

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            tr("Those details do not match an account.")
        case .paymentRequired:
            tr("Your access is not active yet. You will receive an email as soon as it is ready.")
        case .inactive:
            tr("This account is not active. Please contact us.")
        case .notConfigured:
            tr("The assistant is not available right now.")
        case .server(let message):
            message
        case .network:
            tr("Could not reach TheONE. Check your connection.")
        }
    }
}

/// A member's editable profile. Distinct from `Account`, which is identity and
/// billing state the member cannot change from the app.
struct MemberProfile: Codable, Sendable {
    var displayName: String
    var country: String
    var city: String
    var focusAreas: [String]
    var goal: String
    var context: String?

    /// False while these are still the answers given at enrolment.
    let edited: Bool?
}

struct MeResponse: Decodable, Sendable {
    let account: Account
    let profile: MemberProfile?
}

struct ProfileResponse: Decodable, Sendable {
    let profile: MemberProfile
}

/// The option lists the profile editor offers. Mirrors `FOCUS_AREAS` and
/// `GOALS` in the web app's domain module — the server validates against its
/// own copy, so a drift here shows up as a rejected save rather than bad data.
enum ProfileOptions {
    static let focusAreas = [
        "health", "hotels", "property", "lifestyle", "beauty", "wellness", "insurance",
    ]
    static let goals = ["clarity", "access", "longevity", "network"]

    static func label(_ raw: String) -> String {
        tr(english(raw))
    }

    private static func english(_ raw: String) -> String {
        switch raw {
        case "health": return "Health & Longevity"
        case "hotels": return "Luxury Hotels"
        case "property": return "Real Estate"
        case "lifestyle": return "Lifestyle"
        case "beauty": return "Beauty & Skincare"
        case "wellness": return "Wellness Resorts"
        case "insurance": return "Insurance"
        case "clarity": return "Clarity before a decision"
        case "access": return "Access to vetted providers"
        case "longevity": return "Longevity and health span"
        case "network": return "Network and introductions"
        default: return raw.capitalized
        }
    }
}

/// TheONE's areas, which James opens for the member (the server's
/// open_in_app): the start screen shows only POWER AI and TheONE SOS.
enum AppArea: String, Sendable, Hashable, Identifiable {
    case office
    case skinScan = "skin_scan"
    case bodyScan = "body_scan"
    case age, marketplace, match, longevity, health, hotels, travel
    case realEstate = "real_estate"
    case premium
    case sos, messages, profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .office: "TheONE OFFICE"
        case .skinScan: "TheONE SKIN SCAN"
        case .bodyScan: "TheONE BODY SCAN"
        case .age: "TheONE AGE"
        case .marketplace: Area.selection.name
        case .match: "TheONE MATCH"
        case .longevity: Area.longevity.name
        case .health: Area.health.name
        case .hotels: Area.hotels.name
        case .travel: Area.travel.name
        case .realEstate: Area.realestate.name
        case .premium: Area.premium.name
        case .sos: "TheONE SOS"
        case .messages: tr("Messages")
        case .profile: tr("Profile")
        }
    }

    var symbol: String {
        switch self {
        case .office: "briefcase"
        case .skinScan: "face.smiling"
        case .bodyScan: "figure.stand"
        case .age: "clock.arrow.circlepath"
        case .marketplace: Area.selection.symbol
        case .match: "person.2"
        case .longevity: Area.longevity.symbol
        case .health: Area.health.symbol
        case .hotels: Area.hotels.symbol
        case .travel: Area.travel.symbol
        case .realEstate: Area.realestate.symbol
        case .premium: Area.premium.symbol
        case .sos: "cross.case"
        case .messages: "bubble.left.and.bubble.right"
        case .profile: "person"
        }
    }
}
