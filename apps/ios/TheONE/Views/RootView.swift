import SwiftUI

struct RootView: View {
    @State private var session = SessionStore()
    @State private var greeter = Greeter()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // The start screen is the first thing anyone sees, while the stored
        // session is still being checked; its avatar leads on to the sign-in
        // or, once signed in, the member area.
        HomeView()
        .environment(session)
        .environment(greeter)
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
        // Leaving the app starts James' quiet time for the next opening.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, let id = session.account?.id { greeter.noteSeen(id) }
        }
        .task { await session.restore() }
        .animation(.easeInOut(duration: 0.25), value: session.state)
    }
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
        // The system tab bar cuts "TheONE MARKETPLACE" to "TheONE MAR…" and
        // writes in 10 point: it is hidden, and TheONE's own bar below shows
        // every name in full, larger, with "TheONE" set above the name.
        // The bar sits under the pages rather than over them: a safe area
        // inset on the TabView does not reach its pages, so the assistant's
        // input field ended up hidden behind the bar.
        VStack(spacing: 0) {
        TabView(selection: $selection) {
            AssistantView()
                .toolbar(.hidden, for: .tabBar)
                .environment(\.selectArea) { area in
                    switch area {
                    case .marketplace: selection = .selection
                    case .match: selection = .match
                    case .messages: selection = .messages
                    case .profile: selection = .profile
                    default: return false
                    }
                    return true
                }
                .tag(Tab.assistant)
            // TheONE MARKETPLACE took the place of the plain partner list, which
            // is still one tap away inside it.
            SelectionView()
                .toolbar(.hidden, for: .tabBar)
                .tag(Tab.selection)
            MatchView()
                .toolbar(.hidden, for: .tabBar)
                .tag(Tab.match)
            MessagesView()
                .toolbar(.hidden, for: .tabBar)
                .tag(Tab.messages)
            ProfileView()
                .toolbar(.hidden, for: .tabBar)
                .tag(Tab.profile)
        }
        .tint(Theme.aqua)
            // While typing, the keyboard needs the room; the bar returns with it gone.
            // James has the whole screen: the areas are in his menu at the top.
            if !keyboardShown && selection != .assistant {
                TheONETabBar(selection: $selection)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardShown = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardShown = false
        }
    }

    @State private var keyboardShown = false
}

/// TheONE's own tab bar: the symbol above, the full name below in a size
/// that can be read, "TheONE" in small capitals over the product names.
struct TheONETabBar: View {
    @Binding var selection: MainTabs.Tab

    private struct Item {
        let tab: MainTabs.Tab
        let id: String
        let symbol: String
        /// Set small above the name, for TheONE's own products.
        let brand: Bool
        let name: String
    }

    private var items: [Item] {
        [
            Item(tab: .assistant, id: "assistant", symbol: "sparkles", brand: false, name: tr("Assistant")),
            Item(tab: .selection, id: "marketplace", symbol: "bag", brand: true, name: "MARKETPLACE"),
            Item(tab: .match, id: "match", symbol: "person.2", brand: true, name: "MATCH"),
            Item(tab: .messages, id: "messages", symbol: "bubble.left.and.bubble.right", brand: false, name: tr("Messages")),
            Item(tab: .profile, id: "profile", symbol: "person", brand: false, name: tr("Profile")),
        ]
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 { Spacer(minLength: 2) }
                button(item)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background {
            Rectangle()
                .fill(Theme.paper)
                .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
                .shadow(color: Theme.petrolShadow.opacity(0.08), radius: 12, y: -2)
                .ignoresSafeArea(edges: .bottom)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("main.tabbar")
    }

    private func button(_ item: Item) -> some View {
        let selected = selection == item.tab
        let color = selected ? Theme.petrolDeep : Theme.inkFaint
        return Button {
            selection = item.tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: selected && item.symbol != "sparkles" ? "\(item.symbol).fill" : item.symbol)
                    .font(.system(size: 19, weight: selected ? .semibold : .regular))
                    .frame(height: 24)
                VStack(spacing: 0) {
                    if item.brand {
                        Text(verbatim: "TheONE")
                            .font(.theone(9.5, weight: .semibold))
                            .tracking(0.8)
                    }
                    Text(verbatim: item.name)
                        .font(.theone(item.brand ? 12 : 12.5, weight: selected ? .semibold : .medium))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(minHeight: 30, alignment: .top)
            }
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.aquaTint)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.brand ? "TheONE \(item.name)" : item.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("tab.\(item.id)")
    }
}

// MARK: - Moving between areas from James

private struct SelectAreaKey: EnvironmentKey {
    static let defaultValue: ((AppArea) -> Bool)? = nil
}

extension EnvironmentValues {
    /// Set inside the member area: switches to the area's tab and answers true,
    /// or answers false for an area that has no tab of its own.
    var selectArea: ((AppArea) -> Bool)? {
        get { self[SelectAreaKey.self] }
        set { self[SelectAreaKey.self] = newValue }
    }
}
