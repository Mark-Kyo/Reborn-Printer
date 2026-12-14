import PDFKit
import UniformTypeIdentifiers

struct DocumentPart {
    let name: String
    let pages: ClosedRange<Int>
    let firstSheet: Int
}

// Keep source page numbers contiguous in the preview. PrintPlan adds any
// feed marks only when creating the back pass.
struct DocumentStack {
    static let sheetTarget = 50
    private(set) var parts: [DocumentPart] = []
    private(set) var document: PDFDocument?
    private(set) var sheetCount = 0
    private var landscape = false

    var isFull: Bool { sheetCount >= Self.sheetTarget }

    // Keep a large document intact and separate portrait and landscape jobs.
    mutating func append(_ pdf: PDFDocument, name: String) throws -> Bool {
        guard let first = pdf.page(at: 0) else { throw PrintProblem.invalidPDF }
        let sheets = (pdf.pageCount + 1) / 2
        let start = (document?.pageCount ?? 0) + 1
        if let current = document {
            guard landscape == isLandscape(first), sheetCount + sheets <= Self.sheetTarget else { return false }
            // Collect pages first so a failed copy cannot leave a partial document.
            let copies: [PDFPage] = try (0..<pdf.pageCount).map { index in
                guard let page = pdf.page(at: index)?.copy() as? PDFPage else {
                    throw PrintProblem.copyFailed(index + 1)
                }
                return page
            }
            for page in copies { current.insert(page, at: current.pageCount) }
        } else {
            landscape = isLandscape(first)
            document = pdf
        }
        parts.append(DocumentPart(name: name, pages: start...(start + pdf.pageCount - 1), firstSheet: sheetCount + 1))
        sheetCount += sheets
        return true
    }
}

extension NSItemProvider {
    // Read only the file URL, never the contents of every document in a drop.
    @MainActor func droppedFile() async -> URL? {
        await withCheckedContinuation { continuation in
            loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                let url = data.flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                continuation.resume(returning: url?.isFileURL == true ? url : nil)
            }
        }
    }
}
