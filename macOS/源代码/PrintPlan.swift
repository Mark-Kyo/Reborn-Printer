import AppKit
import PDFKit

enum FeedFace: String, CaseIterable, Codable {
    case up = "已印面朝上"
    case down = "已印面朝下"
}

enum FeedEdge: String, CaseIterable, Codable {
    case near = "靠出纸口的一端先入"
    case far = "远离出纸口的一端先入"
}

struct Reload: Codable, Equatable {
    var face: FeedFace = .up
    var edge: FeedEdge = .near

    var description: String { face.localized + tr("，",", ") + edge.localized }
}

struct Profile: Codable, Equatable {
    let reload: Reload
    let reverse: Bool
    let rotateForBook: Bool
    let printerName: String
}

enum BindingEdge: String, CaseIterable {
    case left = "沿左边翻（像书）"
    case top = "沿上边翻（像日历）"
}

enum PrintProblem: LocalizedError {
    case invalidPDF
    case printingRestricted
    case copyFailed(Int)
    case placeholderFailed(Int)
    case saveFailed(String)
    case printSetupFailed

    var errorDescription: String? {
        switch self {
        case .invalidPDF: return tr("无法读取 PDF，或文件没有可打印的页面。","This PDF is unreadable or has no pages.")
        case .printingRestricted: return tr("这个 PDF 的权限设置禁止打印。","Printing is restricted for this PDF.")
        case let .copyFailed(page): return tr("无法准备 PDF 的第 \(page) 页。","Unable to prepare page \(page).")
        case let .placeholderFailed(page): return tr("无法生成第 \(page) 页背面的占位页。","Unable to prepare a placeholder for page \(page).")
        case let .saveFailed(name): return tr("无法保存「\(name)」。","Unable to save “\(name)”.")
        case .printSetupFailed: return tr("无法打开打印对话框。请检查系统打印机设置。","Unable to open the print dialog. Check the printer settings.")
        }
    }
}

enum BatchPage: Equatable {
    case source(Int)
    case placeholder(backOf: Int)

    var label: String {
        switch self {
        case let .source(number): return String(number)
        case let .placeholder(backOf): return tr("占位（第 \(backOf) 页背面）","Blank (back of \(backOf))")
        }
    }

    var placeholderFront: Int? {
        if case let .placeholder(backOf) = self { return backOf }
        return nil
    }
}

enum PageRangeProblem: LocalizedError {
    case empty, syntax, descending, outside(Int)

    var errorDescription: String? {
        switch self {
        case .empty: return tr("请输入页码，例如 1-3，5，8-10。","Enter a page range, e.g. 1-3, 5, 8-10.")
        case .syntax: return tr("请用逗号分隔页码或范围，例如 1-3，5。","Separate pages or ranges with commas, e.g. 1-3, 5.")
        case .descending: return tr("范围的起始页不能大于结束页。","Range must be in ascending order.")
        case let .outside(count): return tr("页码必须在 1 到 \(count) 之间。","Page numbers must be between 1 and \(count).")
        }
    }
}

// Use one-based document numbers throughout, including the reload instructions.
func selectedPages(_ range: String?, pageCount: Int) throws -> IndexSet {
    guard pageCount > 0 else { return [] }
    guard let range else { return IndexSet(integersIn: 1...pageCount) }
    let input = range.folding(options: .widthInsensitive, locale: nil)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !input.isEmpty else { throw PageRangeProblem.empty }
    func number(_ part: String) throws -> Int {
        let text = part.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.allSatisfy({ ("0"..."9").contains($0) }), let n = Int(text) else {
            throw PageRangeProblem.syntax
        }
        guard (1...pageCount).contains(n) else { throw PageRangeProblem.outside(pageCount) }
        return n
    }
    var pages = IndexSet()
    for token in input.components(separatedBy: CharacterSet(charactersIn: ",，、;；")) {
        let bounds = token.components(separatedBy: CharacterSet(charactersIn: "-–—~～至"))
        guard bounds.count <= 2 else { throw PageRangeProblem.syntax }
        let first = try number(bounds[0])
        let last = bounds.count == 2 ? try number(bounds[1]) : first
        guard first <= last else { throw PageRangeProblem.descending }
        pages.insert(integersIn: first...last)
    }
    return pages
}

struct PrintPlan {
    let pages: IndexSet
    let reverse: Bool
    let rotate: Bool
    let reloadAll: Bool

    // Multi-file jobs always use whole documents. These are one-based page
    // numbers in the combined preview, without any synthetic blank pages.
    var fileEnds = IndexSet()

    private var fileSheets: [(front: Int, back: Int?)] {
        var sheets: [(Int, Int?)] = []
        var start = 1
        for end in fileEnds {
            for front in stride(from: start, through: end, by: 2) {
                sheets.append((front, front < end ? front + 1 : nil))
            }
            start = end + 1
        }
        return sheets
    }

    var fronts: [BatchPage] {
        if !fileEnds.isEmpty { return fileSheets.map { .source($0.front) } }
        return pages.enumerated().compactMap { $0.offset.isMultiple(of: 2) ? .source($0.element) : nil }
    }

    var backs: [BatchPage] {
        if !fileEnds.isEmpty {
            let sheets = fileSheets
            guard sheets.contains(where: { $0.back != nil }) else { return [] }
            let backs = sheets.map { $0.back.map(BatchPage.source) ?? .placeholder(backOf: $0.front) }
            return reverse ? Array(backs.reversed()) : backs
        }
        var pages: [BatchPage] = self.pages.enumerated().compactMap {
            $0.offset.isMultiple(of: 2) ? nil : .source($0.element)
        }
        if reloadAll, let last = unpaired {
            pages.append(.placeholder(backOf: last))
        }
        return reverse ? Array(pages.reversed()) : pages
    }

    // A stack of one-page files uses one pass even when it contains many sheets.
    var needsBacks: Bool { pages.count > max(1, fileEnds.count) }
    var sheetCount: Int { fileEnds.isEmpty ? (pages.count + 1) / 2 : fileSheets.count }
    var unpaired: Int? { fileEnds.isEmpty && pages.count > 1 && !pages.count.isMultiple(of: 2) ? pages.last : nil }
    var setAside: Int? { reloadAll ? nil : unpaired }
}

func isLandscape(_ page: PDFPage) -> Bool {
    let size = page.bounds(for: .cropBox).size
    if page.rotation % 180 != 0 { return size.height > size.width }
    return size.width > size.height
}

func makeBatch(from original: PDFDocument, pages: [BatchPage], rotate: Bool = false) throws -> PDFDocument {
    let batch = PDFDocument()
    for (index, entry) in pages.enumerated() {
        let page: PDFPage
        switch entry {
        case let .source(number):
            guard let copy = original.page(at: number - 1)?.copy() as? PDFPage else {
                throw PrintProblem.copyFailed(number)
            }
            if rotate { copy.rotation = (copy.rotation + 180) % 360 }
            page = copy
        case let .placeholder(front):
            let blank = try makePlaceholder(from: original, backOf: front)
            guard let copy = blank.page(at: 0)?.copy() as? PDFPage else {
                throw PrintProblem.placeholderFailed(front)
            }
            page = copy
        }
        batch.insert(page, at: index)
    }
    return batch
}

private func makePlaceholder(from original: PDFDocument, backOf number: Int) throws -> PDFDocument {
    guard let front = original.page(at: number - 1) else {
        throw PrintProblem.placeholderFailed(number)
    }
    var media = front.bounds(for: .mediaBox)
    let crop = front.bounds(for: .cropBox).intersection(media)
    let data = NSMutableData()
    guard !crop.isEmpty, !crop.isInfinite,
          let consumer = CGDataConsumer(data: data as CFMutableData),
          let context = CGContext(consumer: consumer, mediaBox: &media, nil) else {
        throw PrintProblem.placeholderFailed(number)
    }

    // Draw a small mark inside the printable area so drivers see a nonblank page.
    let diameter = min(4, crop.width / 4, crop.height / 4)
    let inset = min(48, crop.height / 5)
    context.beginPDFPage(nil)
    context.setFillColor(gray: 0, alpha: 1)
    context.fillEllipse(in: CGRect(x: crop.midX - diameter / 2, y: crop.minY + inset,
                                   width: diameter, height: diameter))
    context.endPDFPage()
    context.closePDF()

    guard let document = PDFDocument(data: data as Data), let page = document.page(at: 0) else {
        throw PrintProblem.placeholderFailed(number)
    }
    page.setBounds(crop, for: .cropBox)
    page.rotation = front.rotation
    return document
}

func makeCalibration(front: Bool) throws -> PDFDocument {
    let size = CGSize(width: 595, height: 842)
    var paper = CGRect(origin: .zero, size: size)
    let data = NSMutableData()
    guard let consumer = CGDataConsumer(data: data as CFMutableData),
          let context = CGContext(consumer: consumer, mediaBox: &paper, nil) else {
        throw PrintProblem.invalidPDF
    }
    let labels = front ? ["1", "3"] : ["A", "B"]
    for label in labels {
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor.black.setStroke()
        NSBezierPath(roundedRect: CGRect(x: 60, y: 64, width: 475, height: 714),
                     xRadius: 14, yRadius: 14).stroke()

        func draw(_ text: String, at y: CGFloat, font: NSFont) {
            let line = NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: NSColor.black
            ])
            line.draw(at: CGPoint(x: (size.width - line.size().width) / 2, y: y))
        }
        draw("↑", at: 680, font: .systemFont(ofSize: 60, weight: .bold))
        draw(tr("纸张上端","Top of sheet"), at: 644, font: .systemFont(ofSize: 21, weight: .medium))
        draw(label, at: 335, font: .monospacedSystemFont(ofSize: 158, weight: .bold))
        draw(front ? tr("正面校准","Front calibration") : tr("背面校准","Back calibration"), at: 290, font: .systemFont(ofSize: 25, weight: .medium))
        draw("Reborn Printer", at: 104, font: .systemFont(ofSize: 16))
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
    }
    context.closePDF()
    guard let document = PDFDocument(data: data as Data), document.pageCount == 2 else {
        throw PrintProblem.invalidPDF
    }
    return document
}

extension FeedFace {
    var localized:String { tr(rawValue,self == .up ? "Face up" : "Face down") }
}
extension FeedEdge {
    var localized:String { tr(rawValue,self == .near ? "Near end first" : "Far end first") }
}
