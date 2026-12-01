import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import ZIPFoundation
@testable import ZmistCore

/// Builds every upload scenario in code. No file here holds anything personal.
enum FixtureFactory {
    enum Drawing {
        case none, diagram, photo, ruledTable
        /// Thin-line pages of 1.0 spec §3.4: content that must be visual.
        case outlinedBoxesWithArrows, ruledTableWithText, lineChart
        /// Decoration that must not make a page visual.
        case horizontalRule, sectionDividers, pageBorder, headerFooterLines, cornerLogo
    }

    struct PDFPageSpec {
        var text: String
        var drawing: Drawing = .none
    }

    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zmist-fixtures-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Generated prose: `paragraphs` paragraphs about a weather station.
    static func prose(_ seed: Int, paragraphs: Int = 3) -> String {
        (0..<paragraphs).map { index in
            "Розділ \(seed).\(index). Метеостанція на STM32 вимірює температуру датчиком BME280 і передає дані через ESP32. " +
            "Живлення від акумулятора: між вимірюваннями мікроконтролер спить, тому заряду вистачає на кілька місяців. Сторінка \(seed)."
        }.joined(separator: "\n\n")
    }

    static func pdf(_ pages: [PDFPageSpec], in folder: URL, name: String = "note.pdf") throws -> URL {
        let url = folder.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { throw IngestionError.unreadable("pdf context") }
        for page in pages {
            context.beginPDFPage(nil)
            draw(page.drawing, in: context)
            if !page.text.isEmpty {
                drawText(page.text, in: textBox(for: page.drawing), context: context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }

    /// Where the page's prose goes so that it does not overlap the drawing.
    private static func textBox(for drawing: Drawing) -> CGRect {
        switch drawing {
        case .none, .pageBorder, .cornerLogo: CGRect(x: 50, y: 50, width: 495, height: 720)
        case .headerFooterLines: CGRect(x: 50, y: 60, width: 495, height: 720)
        case .horizontalRule, .sectionDividers: CGRect(x: 50, y: 440, width: 495, height: 340)
        case .diagram, .photo, .ruledTable, .outlinedBoxesWithArrows, .ruledTableWithText, .lineChart:
            CGRect(x: 50, y: 600, width: 495, height: 192)
        }
    }

    private static func drawText(_ text: String, in box: CGRect, size: CGFloat = 11, context: CGContext) {
        let attributed = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, size, nil),
        ])
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), CGPath(rect: box, transform: nil), nil)
        CTFrameDraw(frame, context)
    }

    private static func line(from start: CGPoint, to end: CGPoint, in context: CGContext) {
        context.move(to: start)
        context.addLine(to: end)
    }

    private static func draw(_ drawing: Drawing, in context: CGContext) {
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setFillColor(CGColor(gray: 0.3, alpha: 1))
        context.setLineWidth(3)
        switch drawing {
        case .none:
            return
        case .outlinedBoxesWithArrows, .ruledTableWithText, .lineChart, .horizontalRule, .sectionDividers, .pageBorder, .headerFooterLines, .cornerLogo:
            context.setLineWidth(0.75)
            drawThin(drawing, in: context)
        case .diagram:
            // A block diagram as slides and notes draw them: filled blocks, arrows.
            context.setFillColor(CGColor(gray: 0.6, alpha: 1))
            for x in stride(from: 60, to: 500, by: 160) {
                context.fill(CGRect(x: x, y: 250, width: 120, height: 120))
                context.move(to: CGPoint(x: x + 120, y: 310))
                context.addLine(to: CGPoint(x: x + 160, y: 310))
            }
            context.strokePath()
        case .photo:
            context.fill(CGRect(x: 40, y: 40, width: 515, height: 762))
        case .ruledTable:
            for y in stride(from: 150, through: 550, by: 40) {
                context.move(to: CGPoint(x: 50, y: y))
                context.addLine(to: CGPoint(x: 545, y: y))
            }
            for x in stride(from: 50, through: 545, by: 99) {
                context.move(to: CGPoint(x: x, y: 150))
                context.addLine(to: CGPoint(x: x, y: 550))
            }
            context.strokePath()
        }
    }

    /// Drawn the way course notes draw them: 0.75 pt lines, labels inside.
    private static func drawThin(_ drawing: Drawing, in context: CGContext) {
        switch drawing {
        case .outlinedBoxesWithArrows:
            // Three outlined boxes; the arrows stop short of them, as drawing tools leave a gap.
            let labels = ["BME280", "STM32", "ESP32"]
            for (index, x) in [60.0, 230, 400].enumerated() {
                context.stroke(CGRect(x: x, y: 300, width: 120, height: 60))
                drawText(labels[index], in: CGRect(x: x + 30, y: 318, width: 80, height: 20), context: context)
                guard index < 2 else { continue }
                let tip = CGPoint(x: x + 166, y: 330)
                line(from: CGPoint(x: x + 124, y: 330), to: tip, in: context)
                line(from: tip, to: CGPoint(x: tip.x - 6, y: 334), in: context)
                line(from: tip, to: CGPoint(x: tip.x - 6, y: 326), in: context)
            }
            context.strokePath()
        case .ruledTableWithText:
            let columns = stride(from: 50.0, through: 545, by: 99).map { $0 }
            let rows = stride(from: 230.0, through: 550, by: 40).map { $0 }
            for y in rows { line(from: CGPoint(x: 50, y: y), to: CGPoint(x: 545, y: y), in: context) }
            for x in columns { line(from: CGPoint(x: x, y: 230), to: CGPoint(x: x, y: 550), in: context) }
            context.strokePath()
            for (row, y) in rows.dropLast().enumerated() {
                for (column, x) in columns.dropLast().enumerated() {
                    drawText("Рядок \(row + 1), \(column * 7 + row) мА", in: CGRect(x: x + 4, y: y + 8, width: 91, height: 24), size: 9, context: context)
                }
            }
        case .lineChart:
            line(from: CGPoint(x: 80, y: 250), to: CGPoint(x: 80, y: 550), in: context)
            line(from: CGPoint(x: 80, y: 250), to: CGPoint(x: 520, y: 250), in: context)
            for step in 1...10 {
                line(from: CGPoint(x: 80 + Double(step) * 44, y: 250), to: CGPoint(x: 80 + Double(step) * 44, y: 245), in: context)
                line(from: CGPoint(x: 80, y: 250 + Double(step) * 30), to: CGPoint(x: 75, y: 250 + Double(step) * 30), in: context)
            }
            context.strokePath()
            context.move(to: CGPoint(x: 90, y: 300))
            for (step, value) in [340.0, 330, 400, 380, 450, 430, 480, 470, 520].enumerated() {
                context.addLine(to: CGPoint(x: 134 + Double(step) * 44, y: value))
            }
            context.strokePath()
            drawText("Напруга акумулятора, В", in: CGRect(x: 200, y: 215, width: 200, height: 20), size: 9, context: context)
        case .horizontalRule:
            line(from: CGPoint(x: 50, y: 425), to: CGPoint(x: 545, y: 425), in: context)
            context.strokePath()
            drawText(prose(9, paragraphs: 3), in: CGRect(x: 50, y: 50, width: 495, height: 360), context: context)
        case .sectionDividers:
            line(from: CGPoint(x: 50, y: 425), to: CGPoint(x: 545, y: 425), in: context)
            line(from: CGPoint(x: 50, y: 230), to: CGPoint(x: 545, y: 230), in: context)
            context.strokePath()
            drawText(prose(9, paragraphs: 2), in: CGRect(x: 50, y: 245, width: 495, height: 165), context: context)
            drawText(prose(10, paragraphs: 2), in: CGRect(x: 50, y: 90, width: 495, height: 125), context: context)
        case .pageBorder:
            context.stroke(CGRect(x: 20, y: 20, width: 555, height: 802))
        case .headerFooterLines:
            line(from: CGPoint(x: 50, y: 795), to: CGPoint(x: 545, y: 795), in: context)
            line(from: CGPoint(x: 50, y: 45), to: CGPoint(x: 545, y: 45), in: context)
            context.strokePath()
            drawText("Курсовий проєкт · Метеостанція", in: CGRect(x: 50, y: 806, width: 300, height: 16), size: 9, context: context)
            drawText("Сторінка 7", in: CGRect(x: 480, y: 20, width: 65, height: 16), size: 9, context: context)
        case .cornerLogo:
            // A logo at the top and a page-number badge at the bottom, as university templates have.
            context.setFillColor(CGColor(gray: 0.2, alpha: 1))
            context.fillEllipse(in: CGRect(x: 515, y: 790, width: 30, height: 30))
            context.fill(CGRect(x: 30, y: 15, width: 18, height: 18))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fillEllipse(in: CGRect(x: 523, y: 798, width: 14, height: 14))
        case .none, .diagram, .photo, .ruledTable:
            return
        }
    }

    static func jpeg(width: Int = 800, height: Int = 600) throws -> Data {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw IngestionError.unreadable("image context")
        }
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.9, green: 0.7, blue: 0.1, alpha: 1))
        context.fillEllipse(in: CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        guard let image = context.makeImage() else { throw IngestionError.unreadable("image") }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw IngestionError.unreadable("jpeg")
        }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    static func zip(_ entries: [String: Data], in folder: URL, name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        let archive = try Archive(url: url, accessMode: .create)
        for (path, data) in entries.sorted(by: { $0.key < $1.key }) {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { position, size in
                data.subdata(in: Int(position)..<Int(position) + size)
            }
        }
        return url
    }

    static func docx(sections: [(title: String, paragraphs: [String])], table: [[String]] = [], in folder: URL) throws -> URL {
        func run(_ text: String) -> String { "<w:r><w:t xml:space=\"preserve\">\(escape(text))</w:t></w:r>" }
        var body = ""
        for section in sections {
            body += "<w:p><w:pPr><w:pStyle w:val=\"Heading1\"/></w:pPr>\(run(section.title))</w:p>"
            for paragraph in section.paragraphs { body += "<w:p>\(run(paragraph))</w:p>" }
        }
        if !table.isEmpty {
            body += "<w:tbl>" + table.map { row in "<w:tr>" + row.map { "<w:tc><w:p>\(run($0))</w:p></w:tc>" }.joined() + "</w:tr>" }.joined() + "</w:tbl>"
        }
        let document = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:body>\(body)</w:body></w:document>"
        return try zip(["word/document.xml": Data(document.utf8), "[Content_Types].xml": Data("<Types/>".utf8)], in: folder, name: "requirements.docx")
    }

    static func pptx(slides: [(text: String, notes: String, picture: Bool)], in folder: URL, name: String = "slides.pptx") throws -> URL {
        var entries: [String: Data] = ["[Content_Types].xml": Data("<Types/>".utf8)]
        let picture = try jpeg()
        for (index, slide) in slides.enumerated() {
            let number = index + 1
            let paragraphs = slide.text.components(separatedBy: "\n").map { "<a:p><a:r><a:t>\(escape($0))</a:t></a:r></a:p>" }.joined()
            entries["ppt/slides/slide\(number).xml"] = Data("<p:sld xmlns:p=\"p\" xmlns:a=\"a\"><p:txBody>\(paragraphs)</p:txBody></p:sld>".utf8)
            var rels = ""
            if !slide.notes.isEmpty {
                entries["ppt/notesSlides/notesSlide\(number).xml"] = Data("<p:notes xmlns:p=\"p\" xmlns:a=\"a\"><a:p><a:r><a:t>\(escape(slide.notes))</a:t></a:r></a:p></p:notes>".utf8)
                rels += "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesSlide\" Target=\"../notesSlides/notesSlide\(number).xml\"/>"
            }
            if slide.picture {
                entries["ppt/media/image\(number).jpeg"] = picture
                rels += "<Relationship Id=\"rId3\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"../media/image\(number).jpeg\"/>"
            }
            entries["ppt/slides/_rels/slide\(number).xml.rels"] = Data("<Relationships>\(rels)</Relationships>".utf8)
        }
        return try zip(entries, in: folder, name: name)
    }

    static func write(_ text: String, in folder: URL, name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}
