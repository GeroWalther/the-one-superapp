import SwiftUI
import PDFKit
import Vision

/// A contract, letter or other document for TheONE POWER AI to read. Only its
/// text leaves the iPhone: a PDF's own text, or the scanned pages read by the
/// phone's text recognition, on the device.
struct ChatDocument: Sendable, Hashable {
    var name: String
    var pages: Int
    var text: String
}

enum DocumentReader {
    /// The most pages read; a longer document is read up to here.
    static let pageLimit = 60
    /// What the server accepts (DOCUMENT_LIMIT), with room to spare.
    static let textLimit = 148_000

    enum Failure: Error { case unreadable, empty }

    /// Reads a PDF: each page's own text, or, for a scanned page without
    /// any, the page as an image through text recognition.
    static func read(pdf url: URL) async throws -> ChatDocument {
        let name = url.deletingPathExtension().lastPathComponent
        return try await Task.detached(priority: .userInitiated) {
            guard let pdf = PDFDocument(url: url) else { throw Failure.unreadable }
            let count = min(pdf.pageCount, pageLimit)
            var parts: [String] = []
            for index in 0..<count {
                guard let page = pdf.page(at: index) else { continue }
                var text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if text.count < 40, let image = render(page) {
                    let read = recognize(image)
                    if read.count > text.count { text = read }
                }
                if !text.isEmpty { parts.append(text) }
            }
            return try document(name: name, pages: count, parts: parts)
        }.value
    }

    /// Reads photographed or scanned pages through text recognition.
    static func read(images: [UIImage], name: String) async throws -> ChatDocument {
        let pages = Array(images.prefix(pageLimit))
        let cgImages = pages.compactMap { $0.cgImage }
        return try await Task.detached(priority: .userInitiated) {
            let parts = cgImages.map(recognize).filter { !$0.isEmpty }
            return try document(name: name, pages: cgImages.count, parts: parts)
        }.value
    }

    private static func document(name: String, pages: Int, parts: [String]) throws -> ChatDocument {
        guard !parts.isEmpty else { throw Failure.empty }
        let text = parts.count == 1
            ? parts[0]
            : parts.enumerated().map { "[\(tr("Page")) \($0.offset + 1)]\n\($0.element)" }.joined(separator: "\n\n")
        return ChatDocument(name: name, pages: pages, text: String(text.prefix(textLimit)))
    }

    /// A page at about 200 dpi, enough for small print.
    private static func render(_ page: PDFPage) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        let scale = min(2.8, 2400 / max(bounds.width, bounds.height))
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.translateBy(x: 0, y: size.height)
            context.cgContext.scaleBy(x: scale, y: -scale)
            page.draw(with: .mediaBox, to: context.cgContext)
        }
        return image.cgImage
    }

    /// The text on one page, line by line, in whatever language it is in.
    private static func recognize(_ image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The document waiting to go with the next message, above the text field.
struct DocumentChip: View {
    let name: String
    let pages: Int?
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.text")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.accentText)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.aqua.opacity(0.14)))
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name)
                    .font(.theone(14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if let pages {
                    Text(pages == 1 ? tr("1 page") : tr("%@ pages", String(pages)))
                        .font(.theone(12))
                        .foregroundStyle(Theme.inkSoft)
                }
            }
            if let onRemove {
                Spacer(minLength: 0)
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.inkSoft)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Theme.paperSoft))
                }
                .accessibilityLabel(tr("Remove"))
                .accessibilityIdentifier("assistant.document.remove")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.paper)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Theme.aqua.opacity(0.3), lineWidth: 1)
                )
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("assistant.document")
    }
}
