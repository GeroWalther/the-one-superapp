import SwiftUI
import PhotosUI
import VisionKit
import UniformTypeIdentifiers

/// A file that goes with an email: a scanned receipt as PDF, a photo, a file.
struct MailAttachment: Identifiable, Sendable, Hashable {
    let id = UUID()
    var data: Data
    var fileName: String
    var mimeType: String
}

/// Turns photographed pages into one PDF, each page on A4.
enum PDFMaker {
    static func pdf(from images: [UIImage]) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        let margin: CGFloat = 18
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        return renderer.pdfData { context in
            for image in images {
                context.beginPage()
                // Re-encoded as JPEG, so a ten page scan stays small enough to email.
                let compact = image.jpegData(compressionQuality: 0.72).flatMap(UIImage.init(data:)) ?? image
                let area = page.insetBy(dx: margin, dy: margin)
                let scale = min(area.width / compact.size.width, area.height / compact.size.height)
                let size = CGSize(width: compact.size.width * scale, height: compact.size.height * scale)
                compact.draw(in: CGRect(
                    x: area.midX - size.width / 2,
                    y: area.midY - size.height / 2,
                    width: size.width,
                    height: size.height
                ))
            }
        }
    }

    /// "Beleg 2026-12-10 14.32.pdf"
    static func fileName(_ base: String = tr("Document")) -> String {
        let stamp = Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: ".")
        return "\(base) \(stamp).pdf"
    }
}

/// The iPhone's document camera: finds the page edges, straightens and
/// sharpens each page. Not available in the simulator.
struct DocumentScanner: UIViewControllerRepresentable {
    let onFinish: ([UIImage]) -> Void

    static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: ([UIImage]) -> Void
        init(onFinish: @escaping ([UIImage]) -> Void) { self.onFinish = onFinish }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish((0..<scan.pageCount).map(scan.imageOfPage(at:)))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onFinish([])
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onFinish([])
        }
    }
}

/// A PDF kept in TheONE OFFICE, on this iPhone only.
struct OfficeDocument: Identifiable, Hashable {
    let url: URL
    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
    let created: Date
    let size: Int
}

/// The documents folder of TheONE OFFICE. The files stay on the member's
/// iPhone (and in their own iCloud backup); TheONE's servers never see them.
@MainActor
@Observable
final class OfficeDocuments {
    static let shared = OfficeDocuments()

    var documents: [OfficeDocument] = []

    private var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("TheONE OFFICE", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func load() {
        let keys: [URLResourceKey] = [.creationDateKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        documents = urls
            .filter { $0.pathExtension.lowercased() == "pdf" }
            .map { url in
                let values = try? url.resourceValues(forKeys: Set(keys))
                return OfficeDocument(url: url, created: values?.creationDate ?? .distantPast, size: values?.fileSize ?? 0)
            }
            .sorted { $0.created > $1.created }
    }

    /// Keeps a PDF and returns it as an attachment.
    @discardableResult
    func save(_ data: Data, fileName: String) -> MailAttachment {
        var url = folder.appendingPathComponent(fileName)
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\((fileName as NSString).deletingPathExtension) \(counter).pdf")
            counter += 1
        }
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
        load()
        return MailAttachment(data: data, fileName: url.lastPathComponent, mimeType: "application/pdf")
    }

    func rename(_ document: OfficeDocument, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
        guard !clean.isEmpty else { return }
        let target = folder.appendingPathComponent(clean).appendingPathExtension("pdf")
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        try? FileManager.default.moveItem(at: document.url, to: target)
        load()
    }

    func delete(_ document: OfficeDocument) {
        try? FileManager.default.removeItem(at: document.url)
        load()
    }

    func attachment(_ document: OfficeDocument) -> MailAttachment? {
        guard let data = try? Data(contentsOf: document.url) else { return nil }
        return MailAttachment(data: data, fileName: document.url.lastPathComponent, mimeType: "application/pdf")
    }
}

/// The paperclip: scan a document, pick a photo or a file, or take one kept
/// in TheONE OFFICE. Scans and photos become a PDF and are kept in TheONE
/// OFFICE too, so the receipt is there later for the tax adviser.
struct AttachButton<Label: View>: View {
    let onAttach: (MailAttachment) -> Void
    @ViewBuilder var label: () -> Label

    @State private var scanning = false
    @State private var picking = false
    @State private var importing = false
    @State private var choosingKept = false
    @State private var photos: [PhotosPickerItem] = []
    private var documents = OfficeDocuments.shared

    init(onAttach: @escaping (MailAttachment) -> Void, @ViewBuilder label: @escaping () -> Label) {
        self.onAttach = onAttach
        self.label = label
    }

    var body: some View {
        Menu {
            if DocumentScanner.isAvailable {
                Button { scanning = true } label: {
                    SwiftUI.Label(tr("Scan document"), systemImage: "doc.viewfinder")
                }
            }
            Button { picking = true } label: {
                SwiftUI.Label(tr("Choose photo"), systemImage: "photo")
            }
            Button { importing = true } label: {
                SwiftUI.Label(tr("Choose file"), systemImage: "folder")
            }
            Button {
                documents.load()
                choosingKept = true
            } label: {
                SwiftUI.Label { Text(verbatim: "TheONE OFFICE") } icon: { Image(systemName: "tray.full") }
            }
        } label: {
            label()
        }
        .accessibilityIdentifier("attach.menu")
        .fullScreenCover(isPresented: $scanning) {
            DocumentScanner { pages in
                scanning = false
                guard !pages.isEmpty else { return }
                onAttach(documents.save(PDFMaker.pdf(from: pages), fileName: PDFMaker.fileName()))
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $picking, selection: $photos, maxSelectionCount: 10, matching: .images)
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            Task {
                var pages: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        pages.append(image)
                    }
                }
                photos = []
                guard !pages.isEmpty else { return }
                onAttach(documents.save(PDFMaker.pdf(from: pages), fileName: PDFMaker.fileName()))
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image, .data]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { return }
            let type = UTType(filenameExtension: url.pathExtension)
            onAttach(MailAttachment(
                data: data,
                fileName: url.lastPathComponent,
                mimeType: type?.preferredMIMEType ?? "application/octet-stream"
            ))
        }
        .sheet(isPresented: $choosingKept) {
            KeptDocumentPicker { document in
                choosingKept = false
                if let document, let attachment = documents.attachment(document) { onAttach(attachment) }
            }
        }
    }
}

/// Picks one PDF kept in TheONE OFFICE.
private struct KeptDocumentPicker: View {
    let onPick: (OfficeDocument?) -> Void
    private var documents = OfficeDocuments.shared

    init(onPick: @escaping (OfficeDocument?) -> Void) { self.onPick = onPick }

    var body: some View {
        NavigationStack {
            List {
                if documents.documents.isEmpty {
                    Text(tr("No documents yet. Scan a receipt or a letter and it is kept here."))
                        .font(.theone(14))
                        .foregroundStyle(Theme.inkSoft)
                }
                ForEach(documents.documents) { document in
                    Button { onPick(document) } label: { DocumentRow(document: document) }
                }
            }
            .scrollContentBackground(.hidden)
            .paperBackground()
            .navigationTitle(tr("Documents"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(tr("Cancel")) { onPick(nil) }
                }
            }
        }
    }
}

struct DocumentRow: View {
    let document: OfficeDocument

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.richtext")
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 9).fill(Theme.petrolDeep))
            VStack(alignment: .leading, spacing: 2) {
                Text(document.name)
                    .font(.theone(14.5, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                Text("\(document.created.formatted(date: .abbreviated, time: .shortened)) · \(ByteCountFormatter.string(fromByteCount: Int64(document.size), countStyle: .file))")
                    .font(.theone(12))
                    .foregroundStyle(Theme.inkFaint)
            }
        }
    }
}
