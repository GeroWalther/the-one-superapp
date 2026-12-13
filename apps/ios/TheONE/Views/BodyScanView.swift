import Charts
import PhotosUI
import SwiftUI

/// TheONE BODY SCAN: consent, one body photo with weight and waist, the
/// reading, and the before and after.
///
/// The photo is read once by TheONE POWER AI and dropped there; it stays only
/// on this iPhone, where it makes the before and after.
struct BodyScanView: View {
    /// Called when the member wants to talk the scan through with James.
    let onDiscuss: () -> Void

    @Environment(\.dismiss) private var dismiss

    private enum Step: Equatable {
        case consent, capture, details, analysing, result(BodyScan), failed(String)
    }

    @State private var step: Step = UserDefaults.standard.bool(forKey: "body.consent.v1") ? .capture : .consent
    @State private var photo: UIImage?
    @State private var jpeg: Data?
    @State private var picked: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showHistory = false
    @State private var weight = ""
    @State private var waist = ""
    /// The optional second photo, from the side: belly and posture show best there.
    @State private var sidePhoto: UIImage?
    @State private var sideJpeg: Data?
    /// True while the capture step takes the side photo.
    @State private var takingSide = false

    var body: some View {
        NavigationStack {
            ZStack {
                if scanning {
                    // While the photo is taken and read: TheONE petrol.
                    ScanBackground()
                } else {
                    HomeBackground()
                }
                switch step {
                case .consent:
                    consent
                        .powerAIGreeting(tr("Shall we see how your body is changing? One photo a week is enough."))
                case .capture: capture
                case .details: details
                case .analysing: analysing
                case .result(let scan):
                    BodyResultView(scan: scan, onDiscuss: onDiscuss, onCompare: { showHistory = true })
                case .failed(let message): failed(message)
                }
            }
            // A name, so English in every language.
            .navigationTitle(Text(verbatim: "TheONE BODY SCAN"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(scanning ? .dark : .light, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(tr("Close"))
                        .accessibilityIdentifier("body.close")
                }
                if step != .consent {
                    ToolbarItem(placement: .primaryAction) {
                        Button { showHistory = true } label: {
                            Image(systemName: "rectangle.split.2x1")
                        }
                        .accessibilityLabel(tr("Before and after"))
                        .accessibilityIdentifier("body.history")
                    }
                }
            }
            .sheet(isPresented: $showHistory) {
                BodyHistoryView(onNewScan: {
                    showHistory = false
                    step = .capture
                })
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    showCamera = false
                    if let image { use(image) }
                }
                .ignoresSafeArea()
            }
        }
        .tint(Theme.aqua)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    use(image)
                }
                picked = nil
            }
        }
    }

    /// Taking the photo and reading it happen on petrol.
    private var scanning: Bool { step == .capture || step == .analysing }

    // MARK: - Steps

    private var consent: some View {
        ScrollView {
            VStack(spacing: 22) {
                ZStack {
                    RoundedRectangle(cornerRadius: 110, style: .continuous)
                        .fill(Theme.aquaTint)
                        .frame(width: 170, height: 260)
                    Image(systemName: "figure.stand")
                        .font(.system(size: 120, weight: .ultraLight))
                        .foregroundStyle(Theme.aqua)
                    RoundedRectangle(cornerRadius: 120, style: .continuous)
                        .stroke(Theme.aqua.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                        .frame(width: 190, height: 280)
                }
                .accessibilityHidden(true)
                .padding(.top, 24)

                Text(tr("See how your body changes"))
                    .font(.theoneHeading(22))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.heading)

                VStack(alignment: .leading, spacing: 16) {
                    point("sparkles", tr("TheONE POWER AI reads your posture, lightness, contour, muscle tone, skin and vitality, and gives you a plan for the next two weeks."))
                    point("rectangle.split.2x1", tr("Scan once a week during a detox cure or while you eat healthier, and see before and after side by side."))
                    point("lock", tr("Your photos stay only on this iPhone. TheONE uses each photo once for the reading and keeps only the results."))
                    point("heart.text.square", tr("No body fat figure and no judgement of your weight. A wellbeing assessment, not a medical diagnosis."))
                }
                .padding(20)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Theme.panel.opacity(0.85))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.line, lineWidth: 1))
                )

                Button {
                    UserDefaults.standard.set(true, forKey: "body.consent.v1")
                    step = .capture
                } label: {
                    Text(tr("Start TheONE BODY SCAN"))
                        .font(.theone(16, weight: .medium))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 30)
                        .padding(.vertical, 15)
                        .background(PetrolFill().clipShape(Capsule()))
                }
                .accessibilityIdentifier("body.start")
                .padding(.bottom, 30)
            }
            .padding(.horizontal, 22)
        }
    }

    private var capture: some View {
        ScrollView {
            VStack(spacing: 22) {
                // The frame the body fills: 2 : 3, as large as fits above the
                // hints and the buttons (owner, 2026-12-13: larger).
                ZStack {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(.white.opacity(0.08))
                    Image(systemName: takingSide ? "person.fill.turn.right" : "figure.stand")
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.ultraLight)
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.vertical, 40)
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 2, dash: [8, 7]))
                    ScanCorners()
                        .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
                .aspectRatio(2 / 3, contentMode: .fit)
                // Tall, but never so tall that the hints slide under the
                // buttons: about half of the screen's height.
                .containerRelativeFrame(.vertical) { height, _ in height * 0.5 }
                .padding(.horizontal, 8)
                .padding(.top, 8)
                .accessibilityHidden(true)

                Text(takingSide ? tr("Side view") : tr("Front view"))
                    .font(.theone(13, weight: .semibold))
                    .tracking(MemberLanguage.spacing(2))
                    .foregroundStyle(.white)

                ScanHintBox {
                    VStack(alignment: .leading, spacing: 12) {
                        point("tshirt", tr("Fitted sports clothing or swimwear."), inHintBox: true)
                        if takingSide {
                            point("person.fill.turn.right", tr("Stand sideways to the camera, upright and relaxed, from head to knees."), inHintBox: true)
                        } else {
                            point("figure.stand", tr("Stand upright facing the camera, arms relaxed, from head to knees."), inHintBox: true)
                        }
                        point("sun.max", tr("Good light, the same place each time. Use the timer or ask someone to take it."), inHintBox: true)
                    }
                }
                .padding(.horizontal, 22)

            }
            .padding(.bottom, 12)
        }
        // The buttons stay at the bottom of the screen, always in reach,
        // however tall the frame and the hints are (owner, 2026-12-13: the
        // take photo button had slid out of sight).
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: {
                        // Deep petrol with white letters (owner, 2026-12-13).
                        Label(tr("Take photo"), systemImage: "camera")
                            .font(.theone(16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                Capsule()
                                    .fill(Theme.petrolShadow)
                                    .overlay(Capsule().stroke(.white.opacity(0.35), lineWidth: 1))
                            )
                            .shadow(color: .black.opacity(0.3), radius: 10, y: 6)
                    }
                    .accessibilityIdentifier("body.camera")
                }

                HStack(spacing: 24) {
                    PhotosPicker(selection: $picked, matching: .images) {
                        Label(tr("Choose a photo"), systemImage: "photo.on.rectangle")
                            .font(.theone(15, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    .accessibilityIdentifier("body.pick")

                    if takingSide {
                        Button(tr("Without side view")) {
                            takingSide = false
                            step = .details
                        }
                        .font(.theone(14))
                        .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .background(
                LinearGradient(
                    colors: [Theme.petrolDeep.opacity(0), Theme.petrolDeep.opacity(0.92)],
                    startPoint: .top,
                    endPoint: .center
                )
                .ignoresSafeArea()
            )
        }
    }

    private var details: some View {
        ScrollView {
            VStack(spacing: 20) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 6) {
                        if let photo {
                            Image(uiImage: photo)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 150, height: 210)
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        Text(tr("Front view"))
                            .font(.theone(12, weight: .medium))
                            .foregroundStyle(Theme.inkSoft)
                    }
                    VStack(spacing: 6) {
                        Button {
                            takingSide = true
                            step = .capture
                        } label: {
                            if let sidePhoto {
                                Image(uiImage: sidePhoto)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 150, height: 210)
                                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            } else {
                                VStack(spacing: 10) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 26, weight: .light))
                                    Text(tr("Add a side photo"))
                                        .font(.theone(13, weight: .medium))
                                        .multilineTextAlignment(.center)
                                }
                                .foregroundStyle(Theme.accentText)
                                .frame(width: 150, height: 210)
                                .background(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .stroke(Theme.aqua, style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
                                )
                            }
                        }
                        .accessibilityIdentifier("body.side")
                        Text(sidePhoto == nil ? tr("Optional, shows belly and posture best") : tr("Side view"))
                            .font(.theone(12, weight: .medium))
                            .foregroundStyle(Theme.inkSoft)
                            .multilineTextAlignment(.center)
                            .frame(width: 150)
                    }
                }
                .padding(.top, 20)

                VStack(alignment: .leading, spacing: 14) {
                    Text(tr("Your measurements today"))
                        .font(.theoneHeading(17))
                        .foregroundStyle(Theme.heading)
                    Text(tr("Optional. With them you see in kilograms and centimetres what the cure has done."))
                        .font(.theone(13))
                        .foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                    measureField(tr("Weight"), unit: "kg", text: $weight, id: "body.weight")
                    measureField(tr("Waist"), unit: "cm", text: $waist, id: "body.waist")
                }
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Theme.panel.opacity(0.88))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.line, lineWidth: 1))
                )

                Button { Task { await analyse() } } label: {
                    Text(tr("Start the reading"))
                        .font(.theone(16, weight: .medium))
                        .foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(PetrolFill())
                }
                .accessibilityIdentifier("body.analyse")

                Button(tr("Choose another photo")) {
                    takingSide = false
                    step = .capture
                }
                    .font(.theone(14, weight: .medium))
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 22)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func measureField(_ label: String, unit: String, text: Binding<String>, id: String) -> some View {
        HStack {
            Text(label)
                .font(.theone(15))
                .foregroundStyle(Theme.ink)
            Spacer()
            TextField("", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.theone(16, weight: .medium))
                .frame(width: 90)
                .padding(.vertical, 8)
                .padding(.horizontal, 10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.paperSoft))
                .accessibilityIdentifier(id)
            Text(verbatim: unit)
                .font(.theone(14))
                .foregroundStyle(Theme.inkSoft)
                .frame(width: 26, alignment: .leading)
        }
    }

    private var analysing: some View {
        VStack(spacing: 22) {
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .aspectRatio(3 / 4, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                    .overlay(
                        ScanCorners()
                            .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    )
                    .padding(.horizontal, 44)
                    .padding(.top, 20)
            }
            ProgressView().tint(.white)
            Text(tr("TheONE POWER AI is reading your body scan…"))
                .font(.theoneHeading(17))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
            Text(tr("This takes about twenty seconds."))
                .font(.theone(14))
                .foregroundStyle(.white.opacity(0.8))
            Spacer()
        }
        .padding(.horizontal, 24)
    }

    private func failed(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.metering.unknown")
                .font(.system(size: 40, weight: .ultraLight))
                .foregroundStyle(Theme.aqua)
                .padding(.top, 60)
            Text(message)
                .font(.theone(16))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 30)
            Button(tr("Try again")) { step = .capture }
                .font(.theone(16, weight: .medium))
            Spacer()
        }
    }

    private func point(_ symbol: String, _ text: String, inHintBox: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(Theme.aqua)
                .frame(width: 24)
            Text(text)
                .font(.theone(14.5))
                .foregroundStyle(inHintBox ? Theme.petrolDeep : Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Analysis

    private func use(_ image: UIImage) {
        guard let data = image.scaledJPEG() else {
            step = .failed(tr("This photo cannot be used."))
            return
        }
        if takingSide {
            sidePhoto = image
            sideJpeg = data
            takingSide = false
        } else {
            photo = image
            jpeg = data
        }
        step = .details
    }

    private struct Response: Decodable { let scan: BodyScan }

    private func analyse() async {
        guard let jpeg else { step = .capture; return }
        step = .analysing
        var fields = ["language": MemberLanguage.tag]
        let clean = { (text: String) in text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces) }
        if !clean(weight).isEmpty { fields["weightKg"] = clean(weight) }
        if !clean(waist).isEmpty { fields["waistCm"] = clean(waist) }
        do {
            let response: Response = try await APIClient.shared.upload(
                "/body/scans",
                jpeg: jpeg,
                fields: fields,
                extraImages: sideJpeg.map { ["side": $0] } ?? [:],
                timeout: 180
            )
            // The photos stay here, for the before and after; TheONE has none.
            if let photo { BodyPhotoStore.save(photo, for: response.scan.id) }
            if let sidePhoto { BodyPhotoStore.save(sidePhoto, for: response.scan.id, side: true) }
            await BodyReminder.scanned()
            weight = ""
            waist = ""
            sidePhoto = nil
            sideJpeg = nil
            step = .result(response.scan)
        } catch {
            step = .failed((error as? APIError)?.errorDescription ?? tr("Something went wrong. Please try again."))
        }
    }
}

// MARK: - Result

struct BodyResultView: View {
    let scan: BodyScan
    let onDiscuss: (() -> Void)?
    let onCompare: (() -> Void)?

    @State private var photo: UIImage?

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Text(scan.date.formatted(date: .long, time: .omitted))
                    .font(.theone(12, weight: .medium))
                    .tracking(MemberLanguage.spacing(2))
                    .foregroundStyle(Theme.inkFaint)
                    .padding(.top, 20)

                HStack(spacing: 18) {
                    if let photo {
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 96, height: 136)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    ScoreRing(score: scan.overall, size: 120, label: tr("Body score"))
                }

                Text(scan.summary)
                    .font(.theoneHeading(16.5))
                    .lineSpacing(3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 6)
                    .accessibilityIdentifier("body.summary")

                if !scan.change.isEmpty {
                    card(tr("Since your last scan")) {
                        Text(scan.change)
                            .font(.theone(14.5))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let products = scan.products, !products.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(verbatim: "TheONE MARKETPLACE")
                            .font(.theone(11, weight: .medium))
                            .tracking(MemberLanguage.spacing(2.2))
                            .foregroundStyle(Theme.accentText)
                        Text(tr("Chosen for your body"))
                            .font(.theoneHeading(17))
                            .foregroundStyle(Theme.heading)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(products) { product in
                                    NavigationLink {
                                        OfferingDetailView(offering: product)
                                    } label: {
                                        OfferingCard(offering: product, width: 220, showReason: true)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if scan.weightKg != nil || scan.waistCm != nil {
                    HStack(spacing: 12) {
                        if let kg = scan.weightKg { figure(tr("Weight"), BodyWords.measure(kg, unit: "kg")) }
                        if let cm = scan.waistCm { figure(tr("Waist"), BodyWords.measure(cm, unit: "cm")) }
                    }
                }

                card(tr("Your body")) {
                    VStack(spacing: 14) {
                        ForEach(scan.scores, id: \.key) { score in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(BodyWords.label(score.key))
                                        .font(.theone(14.5, weight: .medium))
                                        .foregroundStyle(Theme.ink)
                                    Spacer()
                                    Text("\(score.score)")
                                        .font(.theone(14.5, weight: .semibold))
                                        .foregroundStyle(Theme.accentText)
                                }
                                BodyScoreBar(score: score.score)
                                Text(score.note)
                                    .font(.theone(13))
                                    .foregroundStyle(Theme.inkSoft)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                if !scan.focus.isEmpty {
                    card(tr("What will make the biggest difference")) {
                        list(scan.focus, numbered: false)
                    }
                }

                if !scan.plan.isEmpty {
                    card(tr("Your next two weeks")) {
                        list(scan.plan, numbered: true)
                    }
                }

                if !scan.partners.isEmpty {
                    card(tr("TheONE business partners for you")) {
                        VStack(spacing: 12) {
                            ForEach(scan.partners) { partner in
                                NavigationLink {
                                    PartnerDetailView(partnerId: partner.id)
                                } label: {
                                    HStack(alignment: .top, spacing: 12) {
                                        Image(systemName: ["hotel", "resort"].contains(partner.category) ? "bed.double" : (partner.category == "practice" ? "cross.case" : "leaf"))
                                            .font(.system(size: 18, weight: .light))
                                            .foregroundStyle(Theme.aqua)
                                            .frame(width: 26)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(partner.name)
                                                .font(.theone(15.5, weight: .medium))
                                                .foregroundStyle(Theme.ink)
                                            Text(partner.city)
                                                .font(.theone(12))
                                                .foregroundStyle(Theme.inkFaint)
                                            Text(partner.reason)
                                                .font(.theone(13))
                                                .foregroundStyle(Theme.inkSoft)
                                                .multilineTextAlignment(.leading)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(Theme.inkFaint)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if scan.seeDoctor, !scan.doctorNote.isEmpty {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "stethoscope")
                            .foregroundStyle(Theme.aqua)
                        Text(scan.doctorNote)
                            .font(.theone(14))
                            .foregroundStyle(Theme.ink)
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.aquaTint))
                }

                if onDiscuss != nil {
                    BodyReminderCard()
                }

                if let onCompare {
                    Button(action: onCompare) {
                        Label(tr("Before and after"), systemImage: "rectangle.split.2x1")
                            .font(.theone(15, weight: .medium))
                            .foregroundStyle(Theme.accentText)
                    }
                    .accessibilityIdentifier("body.compare")
                }

                if let onDiscuss {
                    Button(action: onDiscuss) {
                        Label(tr("Talk it through with James"), systemImage: "sparkles")
                            .font(.theone(16, weight: .medium))
                            .foregroundStyle(Theme.onAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(PetrolFill())
                    }
                    .accessibilityIdentifier("body.discuss")
                }

                Text(tr("A wellbeing assessment, not a medical diagnosis. It does not replace advice from a doctor."))
                    .font(.theone(11.5))
                    .foregroundStyle(Theme.inkFaint)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 20)
        }
        .onAppear { photo = BodyPhotoStore.image(for: scan.id) }
    }

    private func figure(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.theone(20, weight: .light))
                .foregroundStyle(Theme.heading)
            Text(label)
                .font(.theone(12))
                .foregroundStyle(Theme.inkFaint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.panel.opacity(0.88)))
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title.uppercased().replacingOccurrences(of: "THEONE", with: "TheONE"))
                .font(.theone(11, weight: .medium))
                .tracking(MemberLanguage.spacing(2.2))
                .foregroundStyle(Theme.accentText)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Theme.panel.opacity(0.88))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.line, lineWidth: 1))
        )
    }

    private func list(_ items: [String], numbered: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .top, spacing: 10) {
                    if numbered {
                        Text("\(index + 1)")
                            .font(.theone(12, weight: .semibold))
                            .foregroundStyle(Theme.accentText)
                            .frame(width: 18)
                    } else {
                        Image(systemName: "sparkle")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.aqua)
                            .frame(width: 18)
                            .padding(.top, 3)
                    }
                    Text(item)
                        .font(.theone(14))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Joana books the next TheONE BODY SCAN a week later in TheONE OFFICE.
struct BodyReminderCard: View {
    @State private var on = BodyReminder.isOn
    @State private var next: Date?
    @State private var busy = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Theme.aqua)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Weekly reminder from Joana"))
                    .font(.theone(15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(on
                     ? String(format: tr("Your next TheONE BODY SCAN is in TheONE OFFICE and your iPhone calendar: %@."),
                              (next ?? BodyReminder.nextDate()).formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))
                     : tr("Joana puts your next scan in TheONE OFFICE and your iPhone calendar, every week at 8 in the morning."))
                    .font(.theone(13))
                    .foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle("", isOn: Binding(get: { on }, set: { value in
                on = value
                busy = true
                Task {
                    if value { next = await BodyReminder.switchOn() } else { await BodyReminder.switchOff() }
                    busy = false
                }
            }))
            .labelsHidden()
            .tint(Theme.aqua)
            .disabled(busy)
            .accessibilityLabel(tr("Weekly reminder from Joana"))
            .accessibilityIdentifier("body.reminder")
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.panel.opacity(0.88))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.line, lineWidth: 1))
        )
    }
}

/// Body score, weight or waist over the weeks.
struct BodyProgressChart: View {
    /// Newest first, as the API sends them.
    let scans: [BodyScan]

    private enum Metric: String, CaseIterable, Identifiable {
        case score, weight, waist
        var id: String { rawValue }
    }

    @State private var metric: Metric = .score

    private var available: [Metric] {
        Metric.allCases.filter { metric in
            scans.compactMap { value($0, metric) }.count >= 2
        }
    }

    private func value(_ scan: BodyScan, _ metric: Metric) -> Double? {
        switch metric {
        case .score: Double(scan.overall)
        case .weight: scan.weightKg
        case .waist: scan.waistCm
        }
    }

    private func title(_ metric: Metric) -> String {
        switch metric {
        case .score: tr("Body score")
        case .weight: tr("Weight")
        case .waist: tr("Waist")
        }
    }

    var body: some View {
        let points = scans.reversed().compactMap { scan in value(scan, metric).map { (scan.date, $0) } }
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Your progress"))
                .font(.theoneHeading(17))
                .foregroundStyle(Theme.heading)
            if available.count > 1 {
                Picker("", selection: $metric) {
                    ForEach(available) { Text(title($0)).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            let values = points.map(\.1)
            let low = (values.min() ?? 0), high = (values.max() ?? 1)
            let pad = max((high - low) * 0.25, metric == .score ? 5 : 1)
            Chart {
                ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                    AreaMark(
                        x: .value("Date", point.0),
                        yStart: .value("Base", low - pad),
                        yEnd: .value(title(metric), point.1)
                    )
                    .foregroundStyle(LinearGradient(colors: [Theme.aqua.opacity(0.25), Theme.aqua.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                    LineMark(x: .value("Date", point.0), y: .value(title(metric), point.1))
                        .foregroundStyle(Theme.petrolDeep)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Date", point.0), y: .value(title(metric), point.1))
                        .foregroundStyle(Theme.petrolDeep)
                        .symbolSize(40)
                        .annotation(position: .top, spacing: 4) {
                            Text(label(point.1))
                                .font(.theone(10.5, weight: .semibold))
                                .foregroundStyle(Theme.inkSoft)
                        }
                }
            }
            .chartYScale(domain: (low - pad)...(high + pad))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 170)
            .accessibilityIdentifier("body.chart")
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.panel.opacity(0.88)))
        .onAppear { if !available.contains(metric), let first = available.first { metric = first } }
    }

    private func label(_ value: Double) -> String {
        switch metric {
        case .score: "\(Int(value))"
        case .weight: BodyWords.measure(value, unit: "kg")
        case .waist: BodyWords.measure(value, unit: "cm")
        }
    }
}

/// The four corner marks of a scan frame, following its rounded corners.
struct ScanCorners: Shape {
    var radius: CGFloat = 30

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: 1, dy: 1)
        let length = min(r.width, r.height) * 0.16
        var path = Path()
        // Top left
        path.move(to: CGPoint(x: r.minX, y: r.minY + length))
        path.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + radius, y: r.minY), radius: radius)
        path.addLine(to: CGPoint(x: r.minX + length, y: r.minY))
        // Top right
        path.move(to: CGPoint(x: r.maxX - length, y: r.minY))
        path.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + radius), radius: radius)
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY + length))
        // Bottom right
        path.move(to: CGPoint(x: r.maxX, y: r.maxY - length))
        path.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX - radius, y: r.maxY), radius: radius)
        path.addLine(to: CGPoint(x: r.maxX - length, y: r.maxY))
        // Bottom left
        path.move(to: CGPoint(x: r.minX + length, y: r.maxY))
        path.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY - radius), radius: radius)
        path.addLine(to: CGPoint(x: r.minX, y: r.maxY - length))
        return path
    }
}

struct BodyScoreBar: View {
    let score: Int

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.aquaTint)
                Capsule()
                    .fill(LinearGradient(colors: [Theme.aquaSoft, Theme.aqua], startPoint: .leading, endPoint: .trailing))
                    .frame(width: proxy.size.width * CGFloat(score) / 100)
            }
        }
        .frame(height: 6)
    }
}

// MARK: - History, before and after

/// Every body scan so far, with the first and latest photo side by side and
/// how weight, waist and the scores moved in between.
struct BodyHistoryView: View {
    let onNewScan: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var scans: [BodyScan] = []
    @State private var loading = true
    /// Which scan is "before"; the first one unless the member picks another.
    @State private var beforeId: String?
    /// Front or side photos in the before and after.
    @State private var showSide = false

    private struct Response: Decodable { let scans: [BodyScan] }

    var body: some View {
        NavigationStack {
            Group {
                if loading && scans.isEmpty {
                    ProgressView().tint(Theme.aqua)
                } else if scans.isEmpty {
                    VStack(spacing: 14) {
                        Text(tr("No TheONE BODY SCAN yet"))
                            .font(.theoneHeading(19))
                            .foregroundStyle(Theme.heading)
                        Button(tr("Start TheONE BODY SCAN"), action: onNewScan)
                            .font(.theone(16, weight: .medium))
                    }
                } else {
                    List {
                        if let latest = scans.first {
                            Section {
                                comparison(latest: latest)
                            }
                            .listRowBackground(Color.clear)
                        }
                        if scans.count >= 2 {
                            Section {
                                BodyProgressChart(scans: scans)
                            }
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                        }
                        Section {
                            ForEach(Array(scans.enumerated()), id: \.element.id) { index, scan in
                                NavigationLink {
                                    BodyResultView(scan: scan, onDiscuss: nil, onCompare: nil)
                                        .background(HomeBackground())
                                } label: {
                                    row(scan, previous: scans[safe: index + 1])
                                }
                                .listRowBackground(Theme.panel.opacity(0.85))
                                .swipeActions(edge: .leading) {
                                    if scan.id != scans.first?.id {
                                        Button(tr("Before")) { beforeId = scan.id }
                                            .tint(Theme.aqua)
                                    }
                                }
                            }
                            .onDelete(perform: delete)
                        } footer: {
                            Text(tr("Swipe right on a scan to make it your before photo."))
                                .font(.theone(12))
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(HomeBackground())
            .navigationTitle(tr("Before and after"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(tr("Close"))
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(action: onNewScan) { Image(systemName: "plus") }
                        .accessibilityLabel(tr("Start TheONE BODY SCAN"))
                }
            }
            .task { await load() }
        }
        .tint(Theme.aqua)
    }

    @ViewBuilder
    private func comparison(latest: BodyScan) -> some View {
        let before = scans.first { $0.id == beforeId } ?? scans.last!
        VStack(spacing: 14) {
            if before.id == latest.id {
                Text(tr("Your first scan. Scan again in a week to see the change."))
                    .font(.theone(14))
                    .foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.center)
                portrait(latest, title: tr("Now"))
            } else {
                if BodyPhotoStore.image(for: before.id, side: true) != nil,
                   BodyPhotoStore.image(for: latest.id, side: true) != nil {
                    Picker("", selection: $showSide) {
                        Text(tr("Front view")).tag(false)
                        Text(tr("Side view")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("body.view")
                }
                HStack(alignment: .top, spacing: 12) {
                    portrait(before, title: tr("Before"))
                    portrait(latest, title: tr("Now"))
                }
                VStack(spacing: 8) {
                    deltaRow(tr("Body score"), text: signed(latest.overall - before.overall))
                    if let a = before.weightKg, let b = latest.weightKg {
                        deltaRow(tr("Weight"), text: BodyWords.delta(b - a, unit: "kg"))
                    }
                    if let a = before.waistCm, let b = latest.waistCm {
                        deltaRow(tr("Waist"), text: BodyWords.delta(b - a, unit: "cm"))
                    }
                    ForEach(latest.scores, id: \.key) { score in
                        if let old = before.scores.first(where: { $0.key == score.key }) {
                            deltaRow(BodyWords.label(score.key), text: signed(score.score - old.score))
                        }
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.panel.opacity(0.88)))
                .accessibilityIdentifier("body.deltas")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private func signed(_ value: Int) -> String {
        value == 0 ? tr("Unchanged") : (value > 0 ? "+\(value)" : "−\(abs(value))")
    }

    private func deltaRow(_ label: String, text: String) -> some View {
        HStack {
            Text(label)
                .font(.theone(14))
                .foregroundStyle(Theme.ink)
            Spacer()
            Text(text)
                .font(.theone(14, weight: .semibold))
                .foregroundStyle(Theme.accentText)
        }
    }

    private func portrait(_ scan: BodyScan, title: String) -> some View {
        VStack(spacing: 6) {
            Group {
                if let image = BodyPhotoStore.image(for: scan.id, side: showSide) ?? BodyPhotoStore.image(for: scan.id) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        Theme.paperSoft
                        Image(systemName: "figure.stand")
                            .font(.system(size: 50, weight: .ultraLight))
                            .foregroundStyle(Theme.inkFaint)
                    }
                }
            }
            .frame(width: 150, height: 210)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text("\(title) · \(scan.overall)")
                .font(.theone(13, weight: .medium))
                .foregroundStyle(Theme.ink)
            Text(scan.date.formatted(date: .abbreviated, time: .omitted))
                .font(.theone(11))
                .foregroundStyle(Theme.inkFaint)
        }
        .accessibilityIdentifier("body.portrait")
    }

    private func row(_ scan: BodyScan, previous: BodyScan?) -> some View {
        HStack(spacing: 14) {
            ScoreRing(score: scan.overall, size: 50, label: "")
            VStack(alignment: .leading, spacing: 3) {
                Text(scan.date.formatted(date: .long, time: .shortened))
                    .font(.theone(15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                HStack(spacing: 10) {
                    if let previous {
                        let delta = scan.overall - previous.overall
                        Text(signed(delta))
                            .font(.theone(13, weight: .semibold))
                            .foregroundStyle(delta >= 0 ? Theme.aqua : Theme.inkSoft)
                    }
                    if let kg = scan.weightKg {
                        Text(BodyWords.measure(kg, unit: "kg"))
                            .font(.theone(13))
                            .foregroundStyle(Theme.inkSoft)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func load() async {
        if let response: Response = try? await APIClient.shared.send("/body/scans") {
            scans = response.scans
        }
        loading = false
    }

    private func delete(at offsets: IndexSet) {
        let removed = offsets.map { scans[$0] }
        scans.remove(atOffsets: offsets)
        for scan in removed {
            BodyPhotoStore.delete(scan.id)
            if beforeId == scan.id { beforeId = nil }
            Task { _ = try? await APIClient.shared.sendRaw("/body/scans?id=\(scan.id)", method: "DELETE") }
        }
    }
}

// MARK: - Camera

/// The iPhone's own camera, with its timer, so the member can take a full
/// body photo alone. Front or back, as they choose in the camera.
struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = .rear
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void
        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}
