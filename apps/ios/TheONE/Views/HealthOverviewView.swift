import SwiftUI
import Charts

/// Health overview in TheONE LONGEVITY: the member's health at a glance, like Apple
/// Health, in TheONE's design. Read from Apple Health with their permission.
struct HealthOverviewView: View {
    @Environment(Greeter.self) private var greeter
    @AppStorage("health.connected") private var connected = false
    @State private var data: [HealthData.Metric: [HealthData.Day]] = [:]
    @State private var loading = false
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !connected {
                    connectCard
                } else if loading && data.isEmpty {
                    ProgressView().tint(Theme.aqua).frame(maxWidth: .infinity).padding(.top, 60)
                } else if data.values.allSatisfy(\.isEmpty) {
                    Text(tr("No data from Apple Health yet. Check in the Health app under Sharing, Apps, TheONE that reading is allowed."))
                        .font(.theone(15))
                        .foregroundStyle(Theme.inkSoft)
                        .glassCard()
                } else {
                    ForEach(HealthData.Metric.allCases) { metric in
                        if let days = data[metric], !days.isEmpty {
                            MetricCard(metric: metric, days: days)
                        }
                    }
                    Button {
                        greeter.talk(tr("How are my health values from Apple Health? What should I improve?"))
                    } label: {
                        Label(tr("Talk it through with James"), systemImage: "bubble.left.and.text.bubble.right")
                            .font(.theone(15, weight: .medium))
                            .foregroundStyle(Theme.accentText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Capsule().stroke(Theme.aqua, lineWidth: 1.2))
                    }
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Text(tr("Disconnect and delete my averages at TheONE"))
                            .font(.theone(13))
                            .frame(maxWidth: .infinity)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(20)
        }
        .background(HomeBackground())
        .navigationTitle(tr("Health overview"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if connected { await refresh() } }
        .refreshable { if connected { await refresh() } }
        .confirmationDialog(tr("Delete your averages at TheONE?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(tr("Delete"), role: .destructive) {
                Task {
                    _ = try? await APIClient.shared.sendRaw("/health/summary", method: "DELETE")
                    connected = false
                    data = [:]
                }
            }
        } message: {
            Text(tr("To stop the reading completely, also turn TheONE off in the Health app under Sharing, Apps."))
        }
    }

    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "heart.text.square")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.aqua)
            Text(tr("Your health at a glance"))
                .font(.theoneHeading(21))
                .foregroundStyle(Theme.heading)
            Text(tr("Steps, sleep, resting heart rate, heart rate variability, VO2max, energy and weight from your iPhone and Apple Watch, in one place. TheONE POWER AI coaches you with your real values."))
                .font(.theone(15))
                .foregroundStyle(Theme.ink)
            Text(tr("Only averages reach TheONE, single measurements stay on your iPhone. Never used for advertising."))
                .font(.theone(13))
                .foregroundStyle(Theme.inkSoft)
            Button {
                Task {
                    if await HealthData.shared.connect() {
                        connected = true
                        await refresh()
                    }
                }
            } label: {
                Label(tr("Connect Apple Health"), systemImage: "heart.fill")
                    .font(.theone(16, weight: .medium))
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(Theme.aqua))
            }
            .disabled(!HealthData.isAvailable)
            .accessibilityIdentifier("health.connect")
        }
        .glassCard()
    }

    private func refresh() async {
        loading = true
        defer { loading = false }
        data = await HealthData.shared.load()
        let metrics = HealthData.summary(data)
        if !metrics.isEmpty {
            _ = try? await APIClient.shared.sendRaw("/health/summary", method: "PUT", body: ["metrics": metrics])
        }
    }
}

extension HealthData.Metric {
    var title: String {
        switch self {
        case .steps: tr("Steps")
        case .sleepHours: tr("Sleep")
        case .restingHeartRate: tr("Resting heart rate")
        case .hrv: tr("Heart rate variability")
        case .vo2max: tr("VO2max")
        case .activeEnergy: tr("Active energy")
        case .weight: tr("Weight")
        }
    }

    var unit: String {
        switch self {
        case .steps: tr("steps")
        case .sleepHours: tr("h")
        case .restingHeartRate: "bpm"
        case .hrv: "ms"
        case .vo2max: "ml/kg/min"
        case .activeEnergy: "kcal"
        case .weight: "kg"
        }
    }

    var symbol: String {
        switch self {
        case .steps: "figure.walk"
        case .sleepHours: "bed.double.fill"
        case .restingHeartRate: "heart.fill"
        case .hrv: "waveform.path.ecg"
        case .vo2max: "lungs.fill"
        case .activeEnergy: "flame.fill"
        case .weight: "scalemass.fill"
        }
    }

    var color: Color {
        switch self {
        case .steps, .activeEnergy: Theme.petrolLight
        case .sleepHours: Color(red: 0.36, green: 0.42, blue: 0.70)
        case .restingHeartRate, .hrv: Color(red: 0.78, green: 0.30, blue: 0.36)
        case .vo2max: Theme.aqua
        case .weight: Theme.gold
        }
    }

    /// Sums over a day read as bars, averages as a line.
    var bars: Bool { self == .steps || self == .activeEnergy || self == .sleepHours }

    func format(_ value: Double) -> String {
        let digits = (self == .sleepHours || self == .weight || self == .vo2max) ? 1 : 0
        return value.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: MemberLanguage.tag)))
    }
}

/// One metric like a card in Apple Health: latest value, 7 day average, 14 days chart.
struct MetricCard: View {
    let metric: HealthData.Metric
    let days: [HealthData.Day]

    var body: some View {
        let recent = Array(days.suffix(14))
        let week = days.filter { $0.date >= Date.now.addingTimeInterval(-7 * 86_400) }.map(\.value)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(metric.title, systemImage: metric.symbol)
                    .font(.theone(14, weight: .semibold))
                    .foregroundStyle(metric.color)
                Spacer()
                if let last = days.last {
                    Text(last.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Locale(identifier: MemberLanguage.tag))))
                        .font(.theone(12))
                        .foregroundStyle(Theme.inkFaint)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(metric.format(days.last?.value ?? 0))
                    .font(.theone(30, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(metric.unit)
                    .font(.theone(14))
                    .foregroundStyle(Theme.inkSoft)
                Spacer()
                if !week.isEmpty {
                    Text(tr("7 day average: %@", metric.format(week.reduce(0, +) / Double(week.count))))
                        .font(.theone(12))
                        .foregroundStyle(Theme.inkSoft)
                }
            }
            Chart(recent) { day in
                if metric.bars {
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value(metric.title, day.value))
                        .foregroundStyle(metric.color.gradient)
                        .cornerRadius(3)
                } else {
                    LineMark(x: .value("Day", day.date, unit: .day), y: .value(metric.title, day.value))
                        .foregroundStyle(metric.color)
                        .interpolationMethod(.catmullRom)
                    PointMark(x: .value("Day", day.date, unit: .day), y: .value(metric.title, day.value))
                        .foregroundStyle(metric.color)
                        .symbolSize(18)
                }
            }
            .chartYScale(domain: .automatic(includesZero: metric.bars))
            .chartXAxis(.hidden)
            .frame(height: 90)
        }
        .glassCard(padding: 16)
        .accessibilityIdentifier("health.metric.\(metric.rawValue)")
    }
}
