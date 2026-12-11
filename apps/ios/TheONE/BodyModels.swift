import Foundation
import UIKit
import Vision

/// TheONE BODY SCAN wire types. Field names match the API exactly.

struct BodyScan: Codable, Sendable, Hashable, Identifiable {
    let id: String
    let createdAt: String
    let overall: Int
    let scores: [SkinScore]
    let summary: String
    /// What changed since the previous scan; empty on the first.
    let change: String
    let focus: [String]
    let plan: [String]
    let weightKg: Double?
    let waistCm: Double?
    let partners: [SkinPartner]
    let products: [Offering]?
    let seeDoctor: Bool
    let doctorNote: String

    var date: Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: createdAt) ?? Date()
    }
}

enum BodyWords {
    /// The six readings, in the order they are shown.
    static func label(_ key: String) -> String {
        switch key {
        case "posture": tr("Posture")
        case "lightness": tr("Lightness")
        case "contour": tr("Contour")
        case "tone": tr("Muscle tone")
        case "skin": tr("Skin")
        case "vitality": tr("Vitality")
        default: key
        }
    }

    /// A measurement the way people say it: "72,5 kg", "84 cm".
    static func measure(_ value: Double, unit: String) -> String {
        let text = value.formatted(.number.precision(.fractionLength(0...1)))
        return "\(text) \(unit)"
    }

    /// A change with its sign: "−2,5 kg", "+1 cm".
    static func delta(_ value: Double, unit: String) -> String {
        if abs(value) < 0.05 { return tr("Unchanged") }
        let text = abs(value).formatted(.number.precision(.fractionLength(0...1)))
        return "\(value < 0 ? "−" : "+")\(text) \(unit)"
    }
}

/// The body photos. They live only on this iPhone, encrypted while it is
/// locked; TheONE never keeps them. They are what makes the before and
/// after, so every scan keeps its photo until the member deletes the scan.
enum BodyPhotoStore {
    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("body", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func file(_ scanId: String) -> URL {
        folder.appendingPathComponent("\(scanId).jpg")
    }

    /// Keeps the photo framed the same way every time (see `BodyFraming`),
    /// so before and after show the body at the same size and place.
    static func save(_ image: UIImage, for scanId: String, side: Bool = false) {
        let framed = BodyFraming.framed(image) ?? image
        guard let jpeg = framed.jpegData(compressionQuality: 0.88) else { return }
        try? jpeg.write(to: file(key(scanId, side)), options: [.atomic, .completeFileProtection])
    }

    static func image(for scanId: String, side: Bool = false) -> UIImage? {
        UIImage(contentsOfFile: file(key(scanId, side)).path)
    }

    static func delete(_ scanId: String) {
        try? FileManager.default.removeItem(at: file(scanId))
        try? FileManager.default.removeItem(at: file(key(scanId, true)))
    }

    private static func key(_ scanId: String, _ side: Bool) -> String {
        side ? "\(scanId)-side" : scanId
    }

    /// Everything, for signing out or deleting the account.
    static func deleteAll() {
        try? FileManager.default.removeItem(at: folder)
    }
}

/// Members take their photos from different distances. Before the photo is
/// kept, Vision finds the head and upper body, and the picture is cut so the
/// upper body always has the same height and the head sits at the same place,
/// front or side: head to above the knees, 3 : 4. Where the photo ends, the
/// frame is filled with a soft light background. Vision needs the iPhone's
/// Neural Engine; where it cannot run (the simulator), the photo stays as it is.
enum BodyFraming {
    static let size = CGSize(width: 900, height: 1200)

    static func framed(_ original: UIImage) -> UIImage? {
        let image = upright(original)
        guard let cgImage = image.cgImage else { return nil }
        let width = image.size.width, height = image.size.height
        let request = VNDetectHumanRectanglesRequest()
        request.upperBodyOnly = true
        guard (try? VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])) != nil,
              let found = request.results?.max(by: { $0.boundingBox.height < $1.boundingBox.height })?.boundingBox,
              found.height > 0.05
        else { return nil }
        // Vision counts from the bottom left, UIKit from the top left.
        let box = CGRect(
            x: found.minX * width,
            y: (1 - found.maxY) * height,
            width: found.width * width,
            height: found.height * height
        )
        // The upper body box runs from the top of the head to about the hips.
        let cropHeight = box.height * 2.0
        let cropWidth = cropHeight * size.width / size.height
        let crop = CGRect(
            x: box.midX - cropWidth / 2,
            y: box.minY - box.height * 0.08,
            width: cropWidth,
            height: cropHeight
        )
        let scale = size.height / crop.height
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.95, green: 0.96, blue: 0.96, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(
                x: -crop.minX * scale,
                y: -crop.minY * scale,
                width: width * scale,
                height: height * scale
            ))
        }
    }

    /// The photo with its orientation applied, so the pixels stand upright.
    private static func upright(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }
}

/// Joana keeps the weekly TheONE BODY SCAN in TheONE OFFICE: when it is
/// switched on, each scan books the next one a week later, at 8 in the
/// morning, and the iPhone calendar gets it too. A scan done early moves
/// the appointment that was still waiting.
@MainActor
enum BodyReminder {
    private static let onKey = "body.weekly.on"
    private static let itemKey = "body.weekly.item"
    private static let dateKey = "body.weekly.date"

    static var isOn: Bool { UserDefaults.standard.bool(forKey: onKey) }

    /// The next appointment after a scan on `day`.
    static func nextDate(after day: Date = Date()) -> Date {
        let calendar = Calendar.current
        let week = calendar.date(byAdding: .day, value: 7, to: day) ?? day
        return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: week) ?? week
    }

    /// Switches the reminder on and books the next scan. Returns when it is.
    @discardableResult
    static func switchOn() async -> Date? {
        UserDefaults.standard.set(true, forKey: onKey)
        return await bookNext()
    }

    static func switchOff() async {
        UserDefaults.standard.set(false, forKey: onKey)
        await removeWaiting()
    }

    /// After a scan: when the reminder is on, the next one a week later.
    static func scanned() async {
        guard isOn else { return }
        await bookNext()
    }

    @discardableResult
    private static func bookNext() async -> Date? {
        await removeWaiting()
        let start = nextDate()
        let item = await OfficeStore.shared.create(
            kind: .event,
            title: "TheONE BODY SCAN",
            startsAt: start,
            endsAt: start.addingTimeInterval(15 * 60),
            allDay: false,
            location: nil,
            notes: tr("Your weekly TheONE BODY SCAN. Same place, same light, fitted sports clothing."),
            remindMinutesBefore: 0
        )
        UserDefaults.standard.set(item?.id, forKey: itemKey)
        UserDefaults.standard.set(start, forKey: dateKey)
        return item == nil ? nil : start
    }

    /// Only an appointment still to come is moved; past ones stay in the diary.
    private static func removeWaiting() async {
        guard let id = UserDefaults.standard.string(forKey: itemKey) else { return }
        UserDefaults.standard.removeObject(forKey: itemKey)
        guard let date = UserDefaults.standard.object(forKey: dateKey) as? Date, date > Date() else { return }
        let item = OfficeStore.shared.items.first { $0.id == id }
        if let item {
            await OfficeStore.shared.delete(item)
        } else {
            OfficeStore.shared.removed(id)
            _ = try? await APIClient.shared.sendRaw("/agenda/\(id)", method: "DELETE")
        }
    }
}
