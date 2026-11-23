import SwiftUI

struct RootView: View {
    @State private var session = SessionStore()
    @State private var greeter = Greeter()
    @State private var incoming = IncomingCalls()
    @State private var activeCall: ActiveCall?

    var body: some View {
        // The start screen is the first thing anyone sees, while the stored
        // session is still being checked; its avatar leads on to the sign-in
        // or, once signed in, the member area.
        Group {
            // A free TheONE CALL account sees TheONE CALL and nothing else.
            if session.isCallOnly {
                MessagesView(callMode: true)
            } else {
                HomeView()
            }
        }
        .environment(session)
        .environment(greeter)
        // TheONE CALL rings wherever the person is in the app.
        .task(id: session.account?.id) {
            if session.account != nil { incoming.start() } else { incoming.stop() }
        }
        .fullScreenCover(item: $incoming.ringing) { call in
            IncomingCallScreen(
                call: call,
                onAccept: {
                    let session = CallSession(name: call.counterpartName)
                    incoming.ringing = nil
                    activeCall = ActiveCall(session: session)
                    Task { await session.answer(call) }
                },
                onDecline: { Task { await incoming.decline() } }
            )
        }
        .fullScreenCover(item: $activeCall) { active in
            CallScreen(session: active.session) { activeCall = nil }
        }
        #if DEBUG
        // Screenshots of TheONE CALL's screens without a real call.
        .task {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-demoCallScreen") {
                activeCall = ActiveCall(session: .preview(name: "Alexandra Reinhardt"))
            } else if args.contains("-demoIncomingCall") {
                incoming.ringing = CallInfo(id: "demo", conversationId: "demo", status: "ringing",
                                            counterpartName: "Alpine Longevity Clinic", incoming: true,
                                            createdAt: "", answeredAt: nil)
            }
        }
        #endif
        // Every launch, as soon as the member is known to be signed in; and
        // again for whoever signs in next, after a sign-out.
        .task(id: session.account?.id) {
            if let account = session.account {
                await greeter.greet(account)
            } else if session.state == .signedOut {
                greeter.reset()
            }
        }
        // Pinned rather than adaptive: the palette is a single light set, so a
        // system dark mode would recolour the chrome and leave the content light.
        .preferredColorScheme(.light)
        .task { await session.restore() }
        .animation(.easeInOut(duration: 0.25), value: session.state)
    }
}

/// A call on screen, for `fullScreenCover(item:)`.
struct ActiveCall: Identifiable {
    let id = UUID()
    let session: CallSession
}

struct MainTabs: View {
    enum Tab: Hashable, Identifiable {
        case assistant, selection, match, messages, profile
        var id: Self { self }
    }

    @State private var selection: Tab

    init(initialTab: Tab = .assistant) {
        _selection = State(initialValue: initialTab)
    }

    var body: some View {
        // `.tabItem` rather than `Tab`: the latter is iOS 18 only, and the app
        // supports iOS 17.
        TabView(selection: $selection) {
            AssistantView()
                .tabItem { Label("Assistant", systemImage: "sparkles") }
                .tag(Tab.assistant)
            // TheONE MARKETPLACE took the place of the plain partner list, which
            // is still one tap away inside it.
            SelectionView()
                .tabItem { Label { Text(verbatim: "TheONE MARKETPLACE") } icon: { Image(systemName: "bag") } }
                .tag(Tab.selection)
            MatchView()
                .tabItem { Label { Text(verbatim: "TheONE MATCH") } icon: { Image(systemName: "person.2") } }
                .tag(Tab.match)
            MessagesView()
                .tabItem { Label("Messages", systemImage: "bubble.left.and.bubble.right") }
                .tag(Tab.messages)
            ProfileView()
                .tabItem { Label("Profile", systemImage: "person") }
                .tag(Tab.profile)
        }
        .tint(Theme.aqua)
    }
}
