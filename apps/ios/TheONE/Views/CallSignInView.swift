import SwiftUI

/// TheONE CALL, free: the mobile number, the code from the SMS (the iPhone
/// fills it in), and for a first time the name. No password, no membership.
struct CallSignInView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    private enum Step: Equatable { case phone, code, name }

    @State private var step: Step = .phone
    @State private var country = Locale.current.region?.identifier ?? "DE"
    @State private var phone = ""
    @State private var code = ""
    @State private var name = ""
    @State private var proof: String?
    @State private var working = false
    @State private var error: String?

    private struct StartResponse: Decodable { let phone: String }
    private struct VerifyResponse: Decodable {
        let needsName: Bool?
        let proof: String?
        let accessToken: String?
        let refreshToken: String?
        let account: Account?
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Text(verbatim: "TheONE CALL")
                        .font(.theone(20, weight: .semibold))
                        .tracking(MemberLanguage.spacing(3))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.top, 30)
                    Text(title)
                        .font(.theoneHeading(26))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Text(subtitle)
                        .font(.theone(15))
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 8)

                    Group {
                        switch step {
                        case .phone:
                            HStack(spacing: 10) {
                                Text(Self.flag(country) + " " + Self.dialCode(country))
                                    .font(.theone(16))
                                    .foregroundStyle(Theme.ink)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 13)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.95)))
                                field(tr("Mobile number"), text: $phone, type: .telephoneNumber, keyboard: .phonePad)
                                    .accessibilityIdentifier("call.phone")
                            }
                        case .code:
                            field(tr("Code from the SMS"), text: $code, type: .oneTimeCode, keyboard: .numberPad)
                                .accessibilityIdentifier("call.code")
                        case .name:
                            field(tr("Your name"), text: $name, type: .name, keyboard: .default)
                                .accessibilityIdentifier("call.name")
                        }
                    }

                    if let error {
                        Text(error)
                            .font(.theone(13))
                            .foregroundStyle(Color(red: 0.85, green: 0.35, blue: 0.35))
                    }

                    Button {
                        Task { await next() }
                    } label: {
                        Group {
                            if working { ProgressView().tint(Theme.onAccent) } else { Text(tr("Continue")) }
                        }
                        .font(.theone(16, weight: .medium))
                        .foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(
                            Capsule()
                                .fill(LinearGradient(colors: [CallPetrol.bright, CallPetrol.base], startPoint: .top, endPoint: .bottom))
                                .overlay(Capsule().stroke(.white.opacity(0.45), lineWidth: 1))
                                .shadow(color: Vortex.abyss.opacity(0.35), radius: 10, y: 5)
                        )
                    }
                    .disabled(working || !canContinue)
                    .opacity(canContinue ? 1 : 0.75)
                    .accessibilityIdentifier("call.continue")

                    Text(tr("Free. Calls and messages with everyone on TheONE CALL."))
                        .font(.theone(15, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: CallPetrol.deep.opacity(0.35), radius: 2, y: 1)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 26)
            }
            .background(CallBackground())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark").foregroundStyle(CallPetrol.deep) }
                        .accessibilityLabel(tr("Close"))
                }
            }
        }
        .tint(CallPetrol.base)
    }

    private var title: String {
        switch step {
        case .phone: tr("Your mobile number")
        case .code: tr("Enter the code")
        case .name: tr("What is your name?")
        }
    }

    private var subtitle: String {
        switch step {
        case .phone: tr("We send you a code by SMS, once. After that you stay signed in.")
        case .code: tr("Your iPhone suggests the code from the SMS above the keyboard.")
        case .name: tr("This is how others see you in TheONE CALL.")
        }
    }

    private var canContinue: Bool {
        switch step {
        case .phone: phone.filter(\.isNumber).count >= 6
        case .code: code.filter(\.isNumber).count >= 4
        case .name: name.trimmingCharacters(in: .whitespaces).count >= 2
        }
    }

    private func next() async {
        error = nil
        working = true
        defer { working = false }
        do {
            switch step {
            case .phone:
                let _: StartResponse = try await APIClient.shared.send(
                    "/call/phone/start", method: "POST",
                    body: ["phone": phone, "country": country, "locale": MemberLanguage.tag],
                    authenticated: false
                )
                step = .code
            case .code:
                let response: VerifyResponse = try await APIClient.shared.send(
                    "/call/phone/verify", method: "POST",
                    body: ["phone": phone, "country": country, "code": code, "device": await UIDeviceName.current],
                    authenticated: false
                )
                if response.needsName == true, let proof = response.proof {
                    self.proof = proof
                    step = .name
                } else {
                    try await finish(response)
                }
            case .name:
                let response: VerifyResponse = try await APIClient.shared.send(
                    "/call/phone/register", method: "POST",
                    body: [
                        "proof": proof ?? "",
                        "displayName": name.trimmingCharacters(in: .whitespaces),
                        "locale": MemberLanguage.tag.hasPrefix("de") ? "de" : "en",
                        "device": await UIDeviceName.current,
                    ],
                    authenticated: false
                )
                try await finish(response)
            }
        } catch {
            self.error = (error as? APIError)?.errorDescription ?? tr("Something went wrong. Please try again.")
        }
    }

    private func finish(_ response: VerifyResponse) async throws {
        guard let access = response.accessToken, let refresh = response.refreshToken, let account = response.account else {
            throw APIError.server(tr("Something went wrong. Please try again."))
        }
        await APIClient.shared.adopt(AuthResponse(accessToken: access, refreshToken: refresh, account: account))
        session.adopt(account)
        dismiss()
    }

    private func field(_ placeholder: String, text: Binding<String>, type: UITextContentType, keyboard: UIKeyboardType) -> some View {
        TextField(placeholder, text: text)
            .textContentType(type)
            .keyboardType(keyboard)
            .font(.theone(17))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.white.opacity(0.95))
                    .shadow(color: Vortex.abyss.opacity(0.12), radius: 8, y: 3)
            )
    }

    private static func flag(_ region: String) -> String {
        region.uppercased().unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map(String.init).joined()
    }

    private static func dialCode(_ region: String) -> String {
        let codes = ["DE": "+49", "AT": "+43", "CH": "+41", "US": "+1", "GB": "+44", "FR": "+33", "IT": "+39", "ES": "+34",
                     "HR": "+385", "RU": "+7", "TR": "+90", "AE": "+971", "CN": "+86", "JP": "+81", "SG": "+65"]
        return codes[region.uppercased()] ?? ""
    }
}
