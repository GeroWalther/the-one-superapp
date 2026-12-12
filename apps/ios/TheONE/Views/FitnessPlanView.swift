import SwiftUI

struct FitnessPlan: Codable, Sendable, Hashable {
    struct Input: Codable, Sendable, Hashable {
        let goal: String
        let level: String
        let days: Int
        let place: String
        let minutes: Int
        let note: String
    }
    struct Exercise: Codable, Sendable, Hashable {
        let name: String
        let sets: String
        let reps: String
        let rest: String
        let note: String
    }
    struct Session: Codable, Sendable, Hashable {
        let day: String
        let title: String
        let exercises: [Exercise]
        let cardio: String
    }
    struct Week: Codable, Sendable, Hashable {
        let week: Int
        let focus: String
        let sessions: [Session]
    }
    let id: String
    let createdAt: String
    let input: Input
    let title: String
    let summary: String
    let weeks: [Week]
    let nutrition: [String]
    let safety: String
}

/// TheONE FITNESS: four weeks to lose weight, build muscle, or both,
/// made for the member by TheONE POWER AI.
struct FitnessPlanView: View {
    @Environment(Greeter.self) private var greeter
    @State private var plan: FitnessPlan?
    @State private var loaded = false
    @State private var making = false
    @State private var editing = false
    @State private var error: String?
    @State private var week = 1
    @State private var openSession: String?

    @State private var goal = "both"
    @State private var level = "intermediate"
    @State private var days = 3
    @State private var place = "gym"
    @State private var minutes = 45
    @State private var note = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if making {
                    HStack(spacing: 14) {
                        ProgressView().tint(Theme.aqua)
                        Text(tr("TheONE POWER AI is making your plan, about a minute…"))
                            .font(.theone(15))
                            .foregroundStyle(Theme.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard()
                } else if let plan, !editing {
                    planView(plan)
                } else if loaded {
                    form
                } else {
                    ProgressView().tint(Theme.aqua).frame(maxWidth: .infinity).padding(.top, 60)
                }
                if let error {
                    Text(error).font(.theone(14)).foregroundStyle(Theme.inkSoft)
                }
            }
            .padding(20)
        }
        .background(HomeBackground())
        .navigationTitle(Text(verbatim: "TheONE FITNESS"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard !loaded else { return }
            struct Response: Decodable { let plan: FitnessPlan? }
            let response: Response? = try? await APIClient.shared.send("/health/fitness")
            plan = response?.plan
            loaded = true
        }
    }

    // MARK: Form

    private var form: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(tr("Your fitness plan"))
                .font(.theoneHeading(21))
                .foregroundStyle(Theme.heading)
            Text(tr("Four weeks, made for you: your goal, your days, your place. TheONE also uses your TheONE BODY SCAN and your health overview."))
                .font(.theone(14))
                .foregroundStyle(Theme.inkSoft)

            choice(tr("Goal"), selection: $goal, options: [("lose", tr("Lose weight")), ("muscle", tr("Build muscle")), ("both", tr("Both"))])
            choice(tr("Level"), selection: $level, options: [("beginner", tr("Beginner")), ("intermediate", tr("Intermediate")), ("advanced", tr("Advanced"))])
            choice(tr("Where"), selection: $place, options: [("gym", tr("Gym")), ("home", tr("Home")), ("outdoor", tr("Outdoor"))])
            Stepper(value: $days, in: 2...6) {
                Text(tr("%d days a week", days)).font(.theone(15)).foregroundStyle(Theme.ink)
            }
            Stepper(value: $minutes, in: 20...90, step: 5) {
                Text(tr("%d minutes per session", minutes)).font(.theone(15)).foregroundStyle(Theme.ink)
            }
            TextField(tr("Anything else? Injuries, pain, equipment"), text: $note, axis: .vertical)
                .font(.theone(15))
                .lineLimit(2...4)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.paperSoft))
            Button(action: make) {
                Text(tr("Make my plan"))
                    .font(.theone(16, weight: .medium))
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(Theme.aqua))
            }
            .accessibilityIdentifier("fitness.make")
            if plan != nil {
                Button(tr("Cancel")) { editing = false }
                    .font(.theone(15))
                    .foregroundStyle(Theme.accentText)
                    .frame(maxWidth: .infinity)
            }
        }
        .glassCard()
    }

    private func choice(_ title: String, selection: Binding<String>, options: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.theone(13, weight: .medium)).foregroundStyle(Theme.inkSoft)
            Picker(title, selection: selection) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented)
        }
    }

    private func make() {
        making = true
        error = nil
        Task {
            defer { making = false }
            do {
                struct Response: Decodable { let plan: FitnessPlan }
                let response: Response = try await APIClient.shared.send("/health/fitness", method: "POST", body: [
                    "goal": goal, "level": level, "days": days, "place": place,
                    "minutes": minutes, "note": note, "language": MemberLanguage.tag,
                ])
                plan = response.plan
                editing = false
                week = 1
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    // MARK: Plan

    private func planView(_ plan: FitnessPlan) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(plan.title)
                    .font(.theoneHeading(21))
                    .foregroundStyle(Theme.heading)
                Text(plan.summary)
                    .font(.theone(15))
                    .foregroundStyle(Theme.ink)
            }
            .glassCard()

            Picker(tr("Week"), selection: $week) {
                ForEach(plan.weeks, id: \.week) { Text(tr("Week %d", $0.week)).tag($0.week) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("fitness.week")

            if let current = plan.weeks.first(where: { $0.week == week }) {
                Text(current.focus)
                    .font(.theone(14))
                    .foregroundStyle(Theme.inkSoft)
                ForEach(Array(current.sessions.enumerated()), id: \.offset) { index, session in
                    sessionCard(session, id: "\(week)-\(index)")
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Label(tr("Nutrition"), systemImage: "fork.knife")
                    .font(.theone(14, weight: .semibold))
                    .foregroundStyle(Theme.accentText)
                ForEach(plan.nutrition, id: \.self) { tip in
                    Text("• \(tip)").font(.theone(14)).foregroundStyle(Theme.ink)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()

            Text(plan.safety)
                .font(.theone(12))
                .foregroundStyle(Theme.inkFaint)

            Button {
                greeter.talk(tr("Let's go through my TheONE FITNESS for this week."))
            } label: {
                Label(tr("Train with James"), systemImage: "bubble.left.and.text.bubble.right")
                    .font(.theone(15, weight: .medium))
                    .foregroundStyle(Theme.accentText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Capsule().stroke(Theme.aqua, lineWidth: 1.2))
            }
            Button {
                goal = plan.input.goal
                level = plan.input.level
                days = plan.input.days
                place = plan.input.place
                minutes = plan.input.minutes
                note = plan.input.note
                editing = true
            } label: {
                Text(tr("Make a new plan"))
                    .font(.theone(14))
                    .foregroundStyle(Theme.accentText)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func sessionCard(_ session: FitnessPlan.Session, id: String) -> some View {
        let open = openSession == id
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                openSession = open ? nil : id
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(session.day.uppercased())
                            .font(.theone(11, weight: .semibold))
                            .tracking(1.4)
                            .foregroundStyle(Theme.accentText)
                        Text(session.title)
                            .font(.theone(16, weight: .medium))
                            .foregroundStyle(Theme.ink)
                    }
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down").foregroundStyle(Theme.inkFaint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("fitness.session")
            if open {
                ForEach(Array(session.exercises.enumerated()), id: \.offset) { _, exercise in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(exercise.name).font(.theone(15, weight: .medium)).foregroundStyle(Theme.ink)
                            Spacer()
                            Text("\(exercise.sets) × \(exercise.reps)")
                                .font(.theone(14, weight: .semibold))
                                .foregroundStyle(Theme.heading)
                        }
                        Text([exercise.rest.isEmpty ? nil : tr("Rest %@", exercise.rest), exercise.note.isEmpty ? nil : exercise.note]
                            .compactMap { $0 }.joined(separator: ". "))
                            .font(.theone(12))
                            .foregroundStyle(Theme.inkSoft)
                    }
                    .padding(.vertical, 4)
                }
                if !session.cardio.isEmpty {
                    Label(session.cardio, systemImage: "figure.run")
                        .font(.theone(14))
                        .foregroundStyle(Theme.ink)
                }
            }
        }
        .glassCard(padding: 16)
    }
}
