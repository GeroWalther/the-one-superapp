import SwiftUI

struct LoginView: View {
    @Environment(SessionStore.self) private var session

    @State private var identifier = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var showCall = false

    private let enrolURL = URL(string: "https://www.theone-superapp.com/en/enroll")!

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                BrandMark(size: 96)
                    .padding(.top, 48)

                Wordmark(size: 30)
                    .padding(.top, 16)

                Text("MEMBERS & BUSINESS PARTNERS")
                    .font(.theone(10, weight: .semibold))
                    .tracking(MemberLanguage.spacing(3))
                    .foregroundStyle(Theme.accentText)
                    .padding(.top, 34)

                Text("Sign in")
                    .font(.theoneHeading(28))
                    .foregroundStyle(Theme.heading)
                    .padding(.top, 8)

                Text("Only live accounts can use the app.")
                    .font(.theone(14))
                    .foregroundStyle(Theme.inkSoft)
                    .padding(.top, 6)

                VStack(spacing: 16) {
                    field("Username or email") {
                        TextField("", text: $identifier)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.username)
                    }

                    field("Password") {
                        HStack {
                            Group {
                                if showPassword {
                                    TextField("", text: $password)
                                } else {
                                    SecureField("", text: $password)
                                }
                            }
                            .textContentType(.password)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                            Button {
                                showPassword.toggle()
                            } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye")
                                    .foregroundStyle(Theme.inkFaint)
                            }
                            .accessibilityLabel(tr(showPassword ? "Hide password" : "Show password"))
                        }
                    }

                    if let error = session.signInError {
                        Text(error)
                            .font(.theone(13))
                            .foregroundStyle(Color(red: 0.95, green: 0.45, blue: 0.45))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 2)
                    }

                    Button {
                        Task { await session.signIn(identifier: identifier, password: password) }
                    } label: {
                        Text(tr(session.isWorking ? "Signing in…" : "Sign in"))
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("login.submit")
                    .disabled(session.isWorking || identifier.isEmpty || password.isEmpty)
                    .opacity(identifier.isEmpty || password.isEmpty ? 0.6 : 1)
                }
                .glassCard(padding: 22)
                .padding(.top, 28)

                VStack(spacing: 10) {
                    Text("Not a member yet?")
                        .font(.theone(13))
                        .foregroundStyle(Theme.inkFaint)

                    // Enrolment is a long, reviewed form with payment at the
                    // end, so it lives on the web rather than being rebuilt
                    // here where it would immediately drift.
                    Link("Apply for access", destination: enrolURL)
                        .font(.theone(14, weight: .medium))
                        .foregroundStyle(Theme.accentText)
                }
                .padding(.top, 26)

                // TheONE CALL: free, with the mobile number, for everyone.
                Button { showCall = true } label: {
                    VStack(spacing: 4) {
                        Text(verbatim: "TheONE CALL")
                            .font(.theone(19, weight: .semibold))
                            .tracking(MemberLanguage.spacing(2.6))
                        Text(tr("Free calls and messages, with your mobile number"))
                            .font(.theone(16, weight: .semibold))
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .padding(.horizontal, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(LinearGradient(colors: [CallPetrol.base, CallPetrol.deep], startPoint: .topLeading, endPoint: .bottomTrailing))
                    )
                }
                .accessibilityIdentifier("login.call")
                .padding(.top, 22)

                Spacer(minLength: 40)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
        }
        .paperBackground()
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $showCall) { CallSignInView() }
    }

    private func field<Content: View>(
        _ label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(tr(label))
                .font(.theone(13, weight: .medium))
                .foregroundStyle(Theme.ink)
            content()
                .font(.theone(16))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.paperSoft)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Theme.line, lineWidth: 1)
                        )
                )
        }
    }
}
