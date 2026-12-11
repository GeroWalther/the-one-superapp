import SwiftUI

/// The first screen of the app, the same piece the website's phone mockup shows:
/// the lockup, the line under it, and the POWER AI storm.
///
/// Two ways in: the avatar top right leads to the account, the storm to the
/// assistant. Signed out, either one asks for the sign-in first and then
/// carries on to where the tap meant to go.
struct HomeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(Greeter.self) private var greeter

    /// Where a tap on the start screen leads: a tab of the member area, one
    /// of TheONE's own areas, or TheONE SKIN SCAN.
    enum Target: Equatable {
        case tab(MainTabs.Tab)
        case area(Area)
        case skin
        case body
        case age
        case wish
        case office
        case sos
    }

    @State private var showLogin = false
    @State private var areaCover: Area?
    @State private var skinCover = false
    @State private var bodyCover = false
    @State private var ageCover = false
    @State private var officeCover = false
    @State private var sosCover = false
    @State private var age = TheONEAgeModel()
    /// The member area shown over the start screen, opened on this tab.
    @State private var destination: MainTabs.Tab?
    /// Where a tap made while signed out was headed, once the sign-in is done.
    @State private var afterLogin: Target = .tab(.profile)
    /// A tap made in the moment after launch, while the stored session is
    /// still being checked; it goes through as soon as the answer is in.
    @State private var waiting: Target?

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    // The start screen: the lockup, the claim and the storm,
                    // with TheONE SOS at the foot. Nothing else.
                    VStack(spacing: 0) {
                        Image("Lockup")
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(height: 173) // the icon as before, the lettering 3 % larger
                            .accessibilityLabel("TheONE Super App")
                            .padding(.top, 28)

                        // The brand's claim, in English in every language.
                        Text(verbatim: "THE POWER AI\nTHAT UNDERSTANDS YOU")
                            .font(.theone(17.1, weight: .semibold))
                            .tracking(1.4)
                            .lineSpacing(4)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Self.headline)
                            .padding(.top, 26)

                        Button { open(.tab(.assistant)) } label: {
                            VortexView {
                                Text(verbatim: "POWER AI")
                                    .font(.theoneHeading(16, medium: true))
                                    .tracking(3.6)
                                    .foregroundStyle(Self.eyeInk)
                            }
                            // The storm is drawn from gradients that change every
                            // frame; a fixed shape keeps the whole disc pressable.
                            .contentShape(Circle())
                        }
                        .buttonStyle(StormPress())
                        .accessibilityLabel("POWER AI")
                        .accessibilityHint("Opens the assistant")
                        .accessibilityIdentifier("home.storm")
                        .frame(width: min(proxy.size.width - 32, 420))
                        .padding(.top, 30)
                    }
                    .frame(maxWidth: .infinity, alignment: .top)

                    // Only the storm and TheONE SOS: after signing in James
                    // greets the member, hears what they want and opens every
                    // area of TheONE for them.
                    Spacer(minLength: 32)
                }
                .frame(maxWidth: .infinity)
            }
            .fullScreenCover(item: $areaCover) { area in
                SelectionView(area: area)
                    .environment(\.closeToHome) { areaCover = nil }
            }
            .fullScreenCover(isPresented: $skinCover) {
                SkinScanView { _ in
                    // Talk it through in the assistant, as from inside it.
                    greeter.talk(tr("I have just done my TheONE SKIN SCAN. What do you recommend for me?"))
                }
            }
            .fullScreenCover(isPresented: $bodyCover) {
                BodyScanView {
                    // Talk it through with James, as from inside the assistant.
                    greeter.talk(tr("I have just done my TheONE BODY SCAN. What do you recommend for me?"))
                }
            }
            .fullScreenCover(isPresented: $officeCover) {
                OfficeView()
            }
            .fullScreenCover(isPresented: $sosCover) {
                SOSView(sendAtOnce: true)
            }
            .fullScreenCover(isPresented: $ageCover, onDismiss: { Task { await age.load() } }) {
                TheONEAgeView(model: age) { words in greeter.talk(words) }
            }
            .scrollBounceBehavior(.basedOnSize)
            // TheONE SOS is for emergencies, so it is always there, at the
            // very bottom of the start screen, in bordeaux.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                SOSBar { open(.sos) }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                    // Lower, into the space above the home indicator, so it
                    // keeps clear of the POWER AI storm.
                    .offset(y: 22)
            }
            .task(id: session.account?.id) {
                if session.account != nil {
                    await age.load()
                }
            }
            .animation(.easeIn(duration: 0.6), value: greeter.text)
        }
        .background(HomeBackground())
        .overlay(alignment: .topTrailing) {
            AvatarButton(signedIn: session.account != nil) {
                // Signed out it is the sign-in, after which James greets the
                // member; signed in it is their profile.
                open(session.account == nil ? .tab(.assistant) : .tab(.profile))
            }
            .padding(.trailing, 20)
            .padding(.top, 8)
        }
        .sheet(isPresented: $showLogin) {
            LoginView()
                .presentationDragIndicator(.visible)
        }
        // A successful sign-in from here goes straight on, so the tap that
        // started it ends where the member meant to go.
        .onChange(of: session.account?.id) { _, id in
            guard id != nil, showLogin else { return }
            showLogin = false
            Task {
                // Let the sheet finish leaving before the cover arrives;
                // presenting both in one pass drops the second.
                try? await Task.sleep(for: .milliseconds(450))
                go(afterLogin)
            }
        }
        .fullScreenCover(item: $destination) { tab in
            MainTabs(initialTab: tab)
                .environment(\.closeToHome) { destination = nil }
        }
        // A result to talk through: close whatever is open over the start
        // screen and bring up the assistant, which sends the member's words.
        .onChange(of: greeter.wantsAssistant) { _, _ in openAssistant() }
        .onChange(of: session.state) { _, _ in
            guard let target = waiting else { return }
            waiting = nil
            open(target)
        }
        // Signing out inside the member area returns here rather than leaving
        // an empty member area on screen.
        .onChange(of: session.account == nil) { _, signedOut in
            if signedOut {
                destination = nil
                areaCover = nil
                skinCover = false
                bodyCover = false
                ageCover = false
                officeCover = false
                sosCover = false
            }
        }
    }

    /// Closes whatever is open over the start screen and brings up the
    /// assistant, where POWER AI's question or the member's words wait.
    private func openAssistant() {
        areaCover = nil
        skinCover = false
        bodyCover = false
        ageCover = false
        officeCover = false
        sosCover = false
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            destination = .assistant
        }
    }

    /// Goes where `target` leads, the member being signed in.
    private func go(_ target: Target) {
        switch target {
        case .tab(let tab): destination = tab
        case .area(let area): areaCover = area
        case .skin: skinCover = true
        case .body: bodyCover = true
        case .age: ageCover = true
        case .office: officeCover = true
        case .sos: sosCover = true
        case .wish:
            // POWER AI asks, aloud and in writing; the member answers in one sentence.
            greeter.say(TheONEWishCard.question)
            greeter.ask(TheONEWishCard.question)
            greeter.wishMode = true
        }
    }

    /// Opens `target`, or the sign-in first when signed out.
    private func open(_ target: Target) {
        switch session.state {
        // The stored session is still being checked; deciding now would open
        // the sign-in for a member who is about to be signed in.
        case .loading: waiting = target
        case .signedIn: go(target)
        case .signedOut:
            afterLogin = target
            showLogin = true
        }
    }

    private static let headline = Color(red: 0.020, green: 0.133, blue: 0.149)
    private static let eyeInk = Color(red: 0.039, green: 0.184, blue: 0.204)
}

/// TheONE SOS at the foot of the start screen: one bordeaux bar, one tap.
private struct SOSBar: View {
    let action: () -> Void
    static let bordeaux = SOSColors.bordeaux

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(verbatim: "SOS")
                    .font(.theone(15, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(Self.bordeaux)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(.white))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "TheONE SOS")
                        .font(.theone(16, weight: .semibold))
                        .tracking(0.8)
                    Text(verbatim: "Help anywhere in the world.\nIn your language.") // always in English, "In your language." on a line of its own
                        .font(.theone(15, weight: .medium))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(.white)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Self.bordeaux))
            .shadow(color: Self.bordeaux.opacity(0.25), radius: 10, y: 4)
        }
        .buttonStyle(StormPress())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("TheONE SOS")
        .accessibilityIdentifier("home.sos")
    }
}

/// A light give under the finger, so the storm reads as something to press.
private struct StormPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// The profile disc in the corner: the storm's dark green with a soft shadow.
private struct AvatarButton: View {
    let signedIn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "person")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(
                    Circle().fill(
                        LinearGradient(
                            colors: [Vortex.aqua700, Vortex.abyss],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                )
                .shadow(color: Vortex.abyss.opacity(0.45), radius: 7, y: 4)
        }
        // Never "Sign in": the sign-in sheet's own button carries that label,
        // and the two would collide for VoiceOver and the UI tests alike.
        .accessibilityLabel("Account")
        .accessibilityHint(signedIn ? "Opens your account" : "Opens the sign-in")
        .accessibilityIdentifier("home.avatar")
    }
}

/// The site's ground behind the phone: pale paper, a petrol wash from the top
/// and three soft ribbons across the middle. Shared with MATCH, so the two
/// feel like one place.
struct HomeBackground: View {
    var body: some View {
        ZStack {
            Color(red: 0.933, green: 0.953, blue: 0.953)
            LinearGradient(
                stops: [
                    .init(color: Vortex.petrol500.opacity(0.30), location: 0),
                    .init(color: Vortex.petrol500.opacity(0.14), location: 0.24),
                    .init(color: Vortex.petrol500.opacity(0), location: 0.48),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            Canvas { context, size in
                let ribbon = Gradient(colors: [
                    .white.opacity(0.95),
                    Color(red: 0.522, green: 0.675, blue: 0.675).opacity(0.22),
                    Color(red: 0.839, green: 0.890, blue: 0.890).opacity(0.10),
                ])
                // The mockup's 260×540 viewBox, stretched to the screen.
                let sx = size.width / 260, sy = size.height / 540
                for offset in [0.0, 40, 80] {
                    var path = Path()
                    path.move(to: CGPoint(x: -30 * sx, y: (250 + offset) * sy))
                    path.addCurve(
                        to: CGPoint(x: 290 * sx, y: (220 + offset) * sy),
                        control1: CGPoint(x: 70 * sx, y: (190 + offset) * sy),
                        control2: CGPoint(x: 170 * sx, y: (320 + offset) * sy)
                    )
                    context.opacity = 0.5
                    context.stroke(
                        path,
                        with: .linearGradient(ribbon, startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)),
                        lineWidth: 34 * sx
                    )
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Returning home from the member area

private struct CloseToHomeKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    /// Set while the member area is shown over the start screen; closes it.
    var closeToHome: (() -> Void)? {
        get { self[CloseToHomeKey.self] }
        set { self[CloseToHomeKey.self] = newValue }
    }
}

private struct HomeButton: ViewModifier {
    @Environment(\.closeToHome) private var closeToHome

    func body(content: Content) -> some View {
        content.toolbar {
            if let closeToHome {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: closeToHome) {
                        Image(systemName: "house")
                    }
                    .accessibilityLabel("Start")
                    .accessibilityIdentifier("home.button")
                }
            }
        }
    }
}

extension View {
    /// A house button, top left, back to the start screen. Shows only while
    /// the member area sits over it.
    func homeButton() -> some View {
        modifier(HomeButton())
    }
}
