import SwiftUI

// MARK: - Models

struct LabMarker: Codable, Sendable, Hashable {
    let key: String
    let name: String
    let value: Double?
    let valueText: String
    let unit: String
    let refLow: Double?
    let refHigh: Double?
    let refText: String
    let status: String
    let note: String

    var outOfRange: Bool { status == "low" || status == "high" }
}

struct LabReport: Codable, Sendable, Hashable, Identifiable {
    let id: String
    let createdAt: String
    let takenAt: String?
    let markers: [LabMarker]
    let summary: String
    let focus: [String]
    let seeDoctor: Bool
    let urgent: Bool
    let doctorNote: String

    /// The day of the blood draw, or the day it was added.
    var day: String { takenAt ?? String(createdAt.prefix(10)) }
    var outOfRange: Int { markers.filter(\.outOfRange).count }
}

struct LabTrend: Codable, Sendable, Hashable {
    struct Point: Codable, Sendable, Hashable {
        let at: String
        let value: Double
        let status: String
    }
    let key: String
    let name: String
    let unit: String
    let points: [Point]
}

struct LabResults: Codable, Sendable {
    let reports: [LabReport]
    let trends: [LabTrend]
}

enum LabFormat {
    private static let parse: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func date(_ day: String) -> Date? { parse.date(from: String(day.prefix(10))) }

    static func show(_ day: String) -> String {
        guard let date = date(day) else { return day }
        return date.formatted(Date.FormatStyle(date: .long, time: .omitted).locale(Locale(identifier: MemberLanguage.tag)))
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: MemberLanguage.tag)))
    }
}

// MARK: - TheONE LAB RESULTS

/// TheONE LAB RESULTS: the member adds a lab report, the iPhone reads its
/// text, TheONE POWER AI explains every value, and each value is followed
/// over the years.
struct LabResultsView: View {
    @Environment(Greeter.self) private var greeter
    @State private var results: LabResults?
    @State private var reading = false
    @State private var error: String?
    @State private var askingConsent = false
    @State private var pending: MailAttachment?
    @AppStorage("labs.consent") private var consented = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                intro
                if reading {
                    readingCard
                }
                if let error {
                    Text(error)
                        .font(.theone(14))
                        .foregroundStyle(Theme.inkSoft)
                        .padding(.horizontal, 20)
                }
                if let results {
                    if results.reports.isEmpty, !reading {
                        Text(tr("No lab report yet. Add your latest blood test and TheONE POWER AI explains every value."))
                            .font(.theoneHeading(15))
                            .foregroundStyle(Theme.inkSoft)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 30)
                    }
                    ForEach(results.reports) { report in
                        NavigationLink {
                            LabReportView(report: report, trends: results.trends) { delete(report) }
                        } label: {
                            reportRow(report)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("labs.report")
                    }
                } else if error == nil {
                    ProgressView().tint(Theme.aqua).frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(.bottom, 40)
        }
        .background(HomeBackground())
        .navigationTitle(Text(verbatim: "TheONE LAB RESULTS"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if results == nil { await load() } }
        .refreshable { await load() }
        .sheet(isPresented: $askingConsent) { consentSheet }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: "TheONE LAB RESULTS")
                .font(.theone(13, weight: .semibold))
                .tracking(1.6)
                .foregroundStyle(Theme.accentText)
            Text(tr("Photograph your lab report or choose the PDF. TheONE POWER AI explains every value and shows how it changes over the years."))
                .font(.theone(15))
                .foregroundStyle(Theme.ink)
            AttachButton(onAttach: add) {
                Label(tr("Add lab report"), systemImage: "drop")
                    .font(.theone(16, weight: .medium))
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(Theme.aqua))
            }
            .disabled(reading)
            .accessibilityIdentifier("labs.add")
        }
        .glassCard()
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    private var readingCard: some View {
        HStack(spacing: 14) {
            ProgressView().tint(Theme.aqua)
            Text(tr("TheONE POWER AI is reading your values…"))
                .font(.theone(15))
                .foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
        .padding(.horizontal, 20)
    }

    private func reportRow(_ report: LabReport) -> some View {
        HStack(spacing: 14) {
            Image(systemName: report.urgent ? "exclamationmark.triangle.fill" : "drop.fill")
                .font(.system(size: 22))
                .foregroundStyle(report.urgent ? LabColors.alert : Theme.aqua)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text(LabFormat.show(report.day))
                    .font(.theone(16, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text(report.outOfRange == 0
                     ? tr("%d values, all within range", report.markers.count)
                     : tr("%d values, %d outside the range", report.markers.count, report.outOfRange))
                    .font(.theone(13))
                    .foregroundStyle(report.outOfRange == 0 ? Theme.accentText : LabColors.off)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Theme.inkFaint)
        }
        .glassCard()
        .padding(.horizontal, 20)
    }

    private var consentSheet: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(tr("Your blood values"))
                .font(.theoneHeading(22))
                .foregroundStyle(Theme.heading)
            Text(tr("Your iPhone reads the report. Only its text goes to TheONE POWER AI for the reading; the photo or PDF stays on your iPhone. TheONE keeps only the values, the date and the explanations, never names, addresses, doctor or lab. You can delete every report at any time."))
                .font(.theone(15))
                .foregroundStyle(Theme.ink)
            Text(tr("The reading is guidance and does not replace your doctor."))
                .font(.theone(14))
                .foregroundStyle(Theme.inkSoft)
            Button {
                consented = true
                askingConsent = false
                if let pending { add(pending) }
                pending = nil
            } label: {
                Text(tr("I agree"))
                    .font(.theone(16, weight: .medium))
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Capsule().fill(Theme.aqua))
            }
            .accessibilityIdentifier("labs.consent")
            Button(tr("Cancel")) {
                pending = nil
                askingConsent = false
            }
            .font(.theone(15))
            .foregroundStyle(Theme.accentText)
            .frame(maxWidth: .infinity)
        }
        .padding(24)
        .presentationDetents([.medium, .large])
    }

    private func load() async {
        do {
            results = try await APIClient.shared.send("/longevity/labs")
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func add(_ attachment: MailAttachment) {
        guard consented else {
            pending = attachment
            askingConsent = true
            return
        }
        reading = true
        error = nil
        Task {
            defer { reading = false }
            do {
                let document = try await LabReader.read(attachment)
                struct Response: Decodable { let report: LabReport }
                let response: Response = try await APIClient.shared.send(
                    "/longevity/labs",
                    method: "POST",
                    body: ["text": document.text, "language": MemberLanguage.tag, "consent": true]
                )
                await load()
                _ = response
            } catch DocumentReader.Failure.empty, DocumentReader.Failure.unreadable {
                error = tr("The report could not be read. Please photograph it again in good light.")
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func delete(_ report: LabReport) {
        Task {
            _ = try? await APIClient.shared.sendRaw("/longevity/labs?id=\(report.id)", method: "DELETE")
            await load()
        }
    }
}

enum LabColors {
    static let off = Theme.gold
    static let alert = Color(red: 0.55, green: 0.10, blue: 0.16)
}

/// Turns what the member picked (a scan, photos as PDF, a file) into text.
enum LabReader {
    static func read(_ attachment: MailAttachment) async throws -> ChatDocument {
        if attachment.mimeType.hasPrefix("image/") {
            guard let image = UIImage(data: attachment.data) else { throw DocumentReader.Failure.unreadable }
            return try await DocumentReader.read(images: [image], name: attachment.fileName)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try attachment.data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try await DocumentReader.read(pdf: url)
    }
}

// MARK: - One report

struct LabReportView: View {
    let report: LabReport
    let trends: [LabTrend]
    let onDelete: () -> Void

    @Environment(Greeter.self) private var greeter
    @Environment(\.dismiss) private var dismiss
    @State private var open: Set<String> = []
    @State private var confirmDelete = false

    private var sorted: [LabMarker] {
        report.markers.filter(\.outOfRange) + report.markers.filter { !$0.outOfRange }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(LabFormat.show(report.day))
                        .font(.theone(13, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(Theme.accentText)
                    Text(report.summary)
                        .font(.theone(16))
                        .foregroundStyle(Theme.ink)
                    if !report.focus.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(report.focus, id: \.self) { item in
                                Label(item, systemImage: "arrow.right.circle")
                                    .font(.theone(14))
                                    .foregroundStyle(Theme.inkSoft)
                            }
                        }
                    }
                }
                .glassCard()

                if report.seeDoctor, !report.doctorNote.isEmpty {
                    Label(report.doctorNote, systemImage: report.urgent ? "exclamationmark.triangle.fill" : "stethoscope")
                        .font(.theone(15, weight: report.urgent ? .medium : .regular))
                        .foregroundStyle(report.urgent ? LabColors.alert : Theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard()
                        .accessibilityIdentifier("labs.doctor")
                }

                Button {
                    greeter.talk(tr("Please explain my blood values from %@ to me.", LabFormat.show(report.day)))
                } label: {
                    Label(tr("Talk it through with James"), systemImage: "bubble.left.and.text.bubble.right")
                        .font(.theone(15, weight: .medium))
                        .foregroundStyle(Theme.accentText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Capsule().stroke(Theme.aqua, lineWidth: 1.2))
                }

                ForEach(Array(sorted.enumerated()), id: \.offset) { _, marker in
                    markerRow(marker)
                }

                Text(tr("Guidance only, it does not replace your doctor."))
                    .font(.theone(12))
                    .foregroundStyle(Theme.inkFaint)
                    .frame(maxWidth: .infinity)

                Button(role: .destructive) { confirmDelete = true } label: {
                    Label(tr("Delete report"), systemImage: "trash")
                        .font(.theone(14))
                        .frame(maxWidth: .infinity)
                }
                .padding(.top, 6)
            }
            .padding(20)
        }
        .background(HomeBackground())
        .navigationTitle(Text(verbatim: "TheONE LAB RESULTS"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(tr("Delete this report?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(tr("Delete report"), role: .destructive) {
                onDelete()
                dismiss()
            }
        }
    }

    private func markerRow(_ marker: LabMarker) -> some View {
        let id = marker.key + marker.name
        let trend = trends.first { $0.key == marker.key && $0.points.count > 1 }
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                if open.contains(id) { open.remove(id) } else { open.insert(id) }
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(marker.name)
                            .font(.theone(15, weight: .medium))
                            .foregroundStyle(Theme.ink)
                        if !marker.refText.isEmpty {
                            Text(tr("Range %@", marker.refText))
                                .font(.theone(12))
                                .foregroundStyle(Theme.inkFaint)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("\(marker.valueText) \(marker.unit)")
                            .font(.theone(16, weight: .semibold))
                            .foregroundStyle(marker.outOfRange ? LabColors.off : Theme.heading)
                        statusText(marker.status)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let low = marker.refLow, let high = marker.refHigh, let value = marker.value, high > low {
                RangeBar(value: value, low: low, high: high)
                    .frame(height: 10)
            }
            if open.contains(id) {
                Text(marker.note)
                    .font(.theone(14))
                    .foregroundStyle(Theme.inkSoft)
                if let trend {
                    TrendLine(trend: trend)
                        .frame(height: 70)
                }
            } else if trend != nil {
                Text(tr("Tap to see the trend"))
                    .font(.theone(12))
                    .foregroundStyle(Theme.accentText)
            }
        }
        .glassCard(padding: 16)
    }

    private func statusText(_ status: String) -> some View {
        let text: String
        switch status {
        case "low": text = tr("Below range")
        case "high": text = tr("Above range")
        case "normal": text = tr("Within range")
        default: text = tr("No range")
        }
        return Text(text)
            .font(.theone(11, weight: .medium))
            .foregroundStyle(status == "normal" ? Theme.accentText : status == "unknown" ? Theme.inkFaint : LabColors.off)
    }
}

/// Where a value sits in the lab's range: the range in petrol, the value as a dot.
struct RangeBar: View {
    let value: Double
    let low: Double
    let high: Double

    var body: some View {
        GeometryReader { geo in
            let span = high - low
            let min = low - span * 0.5
            let max = high + span * 0.5
            let x = { (v: Double) in CGFloat((Swift.min(Swift.max(v, min), max) - min) / (max - min)) * geo.size.width }
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.paperTint).frame(height: 6)
                Capsule().fill(Theme.aqua.opacity(0.35))
                    .frame(width: x(high) - x(low), height: 6)
                    .offset(x: x(low))
                Circle()
                    .fill(value < low || value > high ? LabColors.off : Theme.petrolDeep)
                    .frame(width: 10, height: 10)
                    .offset(x: x(value) - 5)
            }
            .frame(maxHeight: .infinity)
        }
    }
}

/// One value over the years.
struct TrendLine: View {
    let trend: LabTrend

    var body: some View {
        let values = trend.points.map(\.value)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let span = Swift.max(high - low, 0.0001)
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let step = trend.points.count > 1 ? geo.size.width / CGFloat(trend.points.count - 1) : 0
                let point = { (i: Int) in
                    CGPoint(x: CGFloat(i) * step,
                            y: geo.size.height - CGFloat((values[i] - low) / span) * (geo.size.height - 10) - 5)
                }
                Path { path in
                    for i in values.indices {
                        if i == 0 { path.move(to: point(i)) } else { path.addLine(to: point(i)) }
                    }
                }
                .stroke(Theme.aqua, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                ForEach(values.indices, id: \.self) { i in
                    Circle()
                        .fill(trend.points[i].status == "normal" ? Theme.petrolDeep : LabColors.off)
                        .frame(width: 7, height: 7)
                        .position(point(i))
                }
            }
            HStack {
                Text("\(LabFormat.show(trend.points.first!.at)): \(LabFormat.number(values.first!))")
                Spacer()
                Text("\(LabFormat.show(trend.points.last!.at)): \(LabFormat.number(values.last!)) \(trend.unit)")
            }
            .font(.theone(11))
            .foregroundStyle(Theme.inkFaint)
        }
    }
}
