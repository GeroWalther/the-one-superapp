import SwiftUI

struct ProfileView: View {
    @Environment(SessionStore.self) private var session
    @State private var tip: String?
    @State private var loadingTip = false
    @State private var profile: MemberProfile?
    @State private var editing = false
    @State private var sosSettings = false
    @State private var importantDays = false
    @State private var sosModel = SOSModel()

    private let accountURL = URL(string: "https://theone-superapp.vercel.app/en/account")!

    var body: some View {
        NavigationStack {
            ScrollView {
                if let account = session.account {
                    VStack(spacing: 16) {
                        VStack(spacing: 8) {
                            Circle()
                                .fill(Theme.aqua.opacity(0.18))
                                .frame(width: 68, height: 68)
                                .overlay(
                                    Text(String(account.firstName.prefix(1)))
                                        .font(.theone(26, weight: .semibold))
                                        .foregroundStyle(Theme.accentText)
                                )
                            Text(account.displayName)
                                .font(.theoneHeading(19))
                                .foregroundStyle(Theme.heading)
                            Text(verbatim: "@\(account.username) · \(tr(account.role == "partner" ? "Business partner" : account.role.capitalized))")
                                .font(.theone(13))
                                .foregroundStyle(Theme.inkFaint)
                        }
                        .padding(.top, 12)

                        if let tip {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("TODAY")
                                    .font(.theone(10, weight: .semibold))
                                    .tracking(MemberLanguage.spacing(2))
                                    .foregroundStyle(Theme.accentText)
                                Text(tip)
                                    .font(.theone(15))
                                    .foregroundStyle(Theme.ink)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassCard()
                        } else if loadingTip {
                            ProgressView().tint(Theme.aqua).padding(.vertical, 12)
                        }

                        VStack(spacing: 0) {
                            detailRow("Email", account.email)
                            Divider().overlay(Theme.line)
                            detailRow("Status", tr(account.status.replacingOccurrences(of: "_", with: " ").capitalized))
                            if account.successfulReferrals > 0 {
                                Divider().overlay(Theme.line)
                                detailRow("Referrals", "\(account.successfulReferrals)")
                            }
                            if account.freeMonthsGranted > 0 {
                                Divider().overlay(Theme.line)
                                detailRow("Free months", "\(account.freeMonthsGranted)")
                            }
                        }
                        .glassCard(padding: 0)

                        if let profile {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("YOUR PROFILE")
                                    .font(.theone(10, weight: .semibold))
                                    .tracking(MemberLanguage.spacing(2))
                                    .foregroundStyle(Theme.accentText)

                                Text("\(profile.city), \(profile.country)")
                                    .font(.theone(14))
                                    .foregroundStyle(Theme.ink)

                                if !profile.focusAreas.isEmpty {
                                    Text(profile.focusAreas.map(ProfileOptions.label).joined(separator: " · "))
                                        .font(.theone(13))
                                        .foregroundStyle(Theme.inkSoft)
                                }

                                if let context = profile.context, !context.isEmpty {
                                    Text(context)
                                        .font(.theone(13))
                                        .foregroundStyle(Theme.inkSoft)
                                }

                                Button {
                                    editing = true
                                } label: {
                                    Text("Edit profile")
                                }
                                .buttonStyle(GhostButtonStyle())
                                .padding(.top, 4)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .glassCard()
                        }

                        // What TheONE POWER AI keeps in mind, and who TheONE SOS tells.
                        Button { importantDays = true } label: { Text(tr("Important days")) }
                            .buttonStyle(GhostButtonStyle())
                            .accessibilityIdentifier("profile.days")
                        Button { sosSettings = true } label: { Text(tr("TheONE SOS: emergency contacts and health card")) }
                            .buttonStyle(GhostButtonStyle())
                            .accessibilityIdentifier("profile.sos")

                        // Billing and Stripe's own flows stay on the web, where
                        // they already exist.
                        Link(destination: accountURL) {
                            Text(tr(account.role == "partner"
                                 ? "Manage listing & billing"
                                 : "Manage account & billing"))
                        }
                        .buttonStyle(GhostButtonStyle())

                        Button {
                            Task { await session.signOut() }
                        } label: {
                            Text("Sign out")
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 30)
                }
            }
            .paperBackground()
            .navigationTitle("Profile")
            .homeButton()
            .brandedNavigationBar()
        }
        .task {
            await loadTip()
            await loadProfile()
        }
        .sheet(isPresented: $sosSettings) { SOSSettingsView(model: sosModel) }
        .sheet(isPresented: $importantDays) { ImportantDatesView() }
        .sheet(isPresented: $editing) {
            if let profile {
                EditProfileView(initial: profile) { updated in
                    self.profile = updated
                    // The header shows the display name, so a rename has to
                    // reach the session too or the two disagree on screen.
                    Task { await session.refreshAccount() }
                }
            }
        }
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(tr(label))
                .font(.theone(13))
                .foregroundStyle(Theme.inkFaint)
            Spacer()
            Text(value)
                .font(.theone(14))
                .foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func loadTip() async {
        loadingTip = true
        defer { loadingTip = false }
        // A missing tip is not worth an error banner — the assistant may simply
        // not be configured on this deployment.
        let response: TipResponse? = try? await APIClient.shared.send(
            "/tips/daily?language=\(MemberLanguage.tag.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "en")"
        )
        tip = response?.tip
    }

    private func loadProfile() async {
        let response: MeResponse? = try? await APIClient.shared.send("/me")
        profile = response?.profile
    }

    private struct TipResponse: Decodable { let tip: String }
}
