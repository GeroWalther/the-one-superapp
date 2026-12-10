import SwiftUI

struct LoginView: View {
    @Environment(SessionStore.self) private var session

    @State private var identifier = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var applying: ApplicantKind?


    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                BrandMark(size: 84)
                    .padding(.top, 40)

                Wordmark(size: 28)
                    .padding(.top, 14)

                // One white card holds everything, as on the website's sign-in
                // page: eyebrow, heading, form, and the way in for applicants.
                VStack(alignment: .leading, spacing: 0) {
                    Text("MEMBERS & BUSINESS PARTNERS")
                        .font(.theone(10.5, weight: .semibold))
                        .tracking(MemberLanguage.spacing(2.6))
                        .foregroundStyle(Theme.petrolLight)

                    Text("Sign in")
                        .font(.theoneHeading(30))
                        .foregroundStyle(Theme.ink)
                        .padding(.top, 12)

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
                                .foregroundStyle(Color(red: 0.85, green: 0.3, blue: 0.3))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 2)
                        }

                        Button {
                            Task { await session.signIn(identifier: identifier, password: password) }
                        } label: {
                            HStack(spacing: 8) {
                                Text(tr(session.isWorking ? "Signing in…" : "Sign in"))
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("login.submit")
                        .disabled(session.isWorking || identifier.isEmpty || password.isEmpty)
                        .opacity(identifier.isEmpty || password.isEmpty ? 0.75 : 1)
                    }
                    .padding(.top, 24)

                    Rectangle()
                        .fill(Theme.line)
                        .frame(height: 1)
                        .padding(.vertical, 24)

                    // Applying happens here in the app, with no link out and no
                    // word about prices: the App Store does not allow pointing
                    // members to an outside purchase. Terms follow by email.
                    VStack(spacing: 12) {
                        Text("Not a member yet?")
                            .font(.theone(14, weight: .medium))
                            .foregroundStyle(Theme.inkSoft)

                        Button {
                            applying = .member
                        } label: {
                            Text(tr("Apply as a member"))
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("login.applyMember")

                        Button {
                            applying = .partner
                        } label: {
                            Text(tr("Apply as a business partner"))
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("login.applyPartner")

                        Text("Every application is reviewed personally. We reply by email.")
                            .font(.theone(12.5))
                            .foregroundStyle(Theme.inkFaint)
                            .multilineTextAlignment(.center)
                            .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 30)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Theme.panel)
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .stroke(Theme.line, lineWidth: 1)
                        )
                        .shadow(color: Theme.petrolShadow.opacity(0.10), radius: 24, y: 10)
                )
                .padding(.top, 28)

                Spacer(minLength: 40)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
        }
        .paperBackground()
        .scrollDismissesKeyboard(.interactively)
        .sheet(item: $applying) { kind in
            ApplyView(kind: kind)
        }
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
