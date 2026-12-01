import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import ZIPFoundation
@testable import ZmistCore

/// Builds every upload scenario in code. No file here holds anything personal.
enum FixtureFactory {
    enum Drawing { case none, diagram, photo, ruledTable }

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
                let attributed = NSAttributedString(string: page.text, attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 11, nil),
                ])
                let framesetter = CTFramesetterCreateWithAttributedString(attributed)
                let textBox = page.drawing == .none ? CGRect(x: 50, y: 50, width: 495, height: 742) : CGRect(x: 50, y: 600, width: 495, height: 192)
                let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), CGPath(rect: textBox, transform: nil), nil)
                CTFrameDraw(frame, context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }

    private static func draw(_ drawing: Drawing, in context: CGContext) {
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setFillColor(CGColor(gray: 0.3, alpha: 1))
        context.setLineWidth(3)
        switch drawing {
        case .none:
            return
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
