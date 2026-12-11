import SwiftUI

/// A call TheONE POWER AI offers to make for the member (TheONE WISH).
struct CallTask: Decodable, Sendable, Hashable {
    let id: String
    let business: String
    let phone: String
    let task: String
    let language: String
    let status: String
    let outcome: String?

    static func from(_ object: Any) -> CallTask? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object)
        else { return nil }
        return try? JSONDecoder().decode(CallTask.self, from: data)
    }
}

/// The call as a card in the conversation: who, what, and one button to call.
struct CallTaskCard: View {
    let task: CallTask
    let starting: Bool
    let onCall: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "phone.arrow.up.right.fill")
                    .font(.system(size: 13, weight: .semibold))
                Text(verbatim: "TheONE WISH")
                    .font(.theone(11, weight: .semibold))
                    .tracking(MemberLanguage.spacing(2))
            }
            .foregroundStyle(Theme.accentText)

            Text(task.business)
                .font(.theoneHeading(18, medium: true))
                .foregroundStyle(Theme.heading)
            Text(task.phone)
                .font(.theone(13))
                .foregroundStyle(Theme.inkFaint)

            switch task.status {
            case "proposed", "failed", "not_configured":
                if task.status == "not_configured" {
                    Text(tr("Calls by TheONE POWER AI are being switched on. Until then you can call yourself."))
                        .font(.theone(13)).foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                } else if task.status == "failed" {
                    Text(tr("The call did not go through. Try again or call yourself."))
                        .font(.theone(13)).foregroundStyle(Theme.inkSoft)
                }
                Button(action: onCall) {
                    HStack {
                        if starting { ProgressView().tint(.white) }
                        Text(tr("TheONE POWER AI calls for me"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(starting)
                .accessibilityIdentifier("calltask.call")
                if let url = URL(string: "tel:\(task.phone.filter { $0.isNumber || $0 == "+" })") {
                    Link(tr("Call myself"), destination: url)
                        .font(.theone(14, weight: .medium))
                        .foregroundStyle(Theme.accentText)
                        .frame(maxWidth: .infinity)
                }
            case "calling":
                HStack(spacing: 8) {
                    ProgressView().tint(Theme.aqua)
                    Text(tr("TheONE POWER AI is on the phone for you…"))
                        .font(.theone(14)).foregroundStyle(Theme.ink)
                }
            default:
                Label(tr("Call finished"), systemImage: "checkmark.circle.fill")
                    .font(.theone(14, weight: .semibold))
                    .foregroundStyle(Theme.accentText)
                if let outcome = task.outcome, !outcome.isEmpty {
                    Text(outcome)
                        .font(.theone(14.5))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: 320, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.paper)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Vortex.aqua700.opacity(0.18), lineWidth: 1))
        )
        .accessibilityIdentifier("calltask.card")
    }
}
