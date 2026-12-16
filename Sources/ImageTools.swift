import Foundation
import AppKit
import CoreGraphics
import ImageIO

// Що скануємо / як
enum ScanKind: String, CaseIterable, Identifiable { case document, image; var id: String { rawValue } }
enum ColorKind: String, CaseIterable, Identifiable { case color, gray, bw; var id: String { rawValue } }
enum ImageFormat: String, CaseIterable, Identifiable { case jpeg, png; var id: String { rawValue } }

struct ScanSettings {
    var kind: ScanKind = .document
    var color: ColorKind = .color
    var dpi: Int = 300
    var format: ImageFormat = .jpeg
}

/// Одна відсканована сторінка документа (зберігається стиснутою, щоб не займати пам'ять)
struct PageData: Identifiable {
    let id = UUID()
    let width: Int
    let height: Int
    let dpi: Int
    let jpeg: Data?      // кольорова / сіра сторінка
    let mono: CGImage?   // чорно-біла (1 біт)
    let thumb: NSImage

    func pdfImage() -> CGImage? {
        if let m = mono { return m }
        guard let d = jpeg, let p = CGDataProvider(data: d as CFData) else { return nil }
        return CGImage(jpegDataProviderSource: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

enum ImageTools {
    static func load(_ url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func thumbnail(_ img: CGImage, maxSide: Int = 700) -> NSImage {
        let scale = min(1.0, Double(maxSide) / Double(max(img.width, img.height, 1)))
        let w = max(1, Int(Double(img.width) * scale)), h = max(1, Int(Double(img.height) * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return NSImage(size: NSSize(width: w, height: h))
        }
        ctx.interpolationQuality = .high
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let t = ctx.makeImage() else { return NSImage(size: NSSize(width: w, height: h)) }
        return NSImage(cgImage: t, size: NSSize(width: w, height: h))
    }

    /// Чорно-біле (1 біт) з автоматичним порогом (метод Оцу) — чистий текст, малий файл
    static func toMono(_ img: CGImage) -> CGImage? {
        let w = img.width, h = img.height
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let base = ctx.data else { return nil }
        let stride = ctx.bytesPerRow
        let px = base.bindMemory(to: UInt8.self, capacity: stride * h)

        var hist = [Int](repeating: 0, count: 256)
        for y in 0..<h {
            let row = y * stride
            for x in 0..<w { hist[Int(px[row + x])] += 1 }
        }
        let t = otsu(hist, total: w * h)

        let rowBytes = (w + 7) / 8
        var out = [UInt8](repeating: 0, count: rowBytes * h)
        out.withUnsafeMutableBufferPointer { o in
            for y in 0..<h {
                let row = y * stride, orow = y * rowBytes
                for x in 0..<w where px[row + x] > t {
                    o[orow + (x >> 3)] |= UInt8(truncatingIfNeeded: 0x80 >> (x & 7))
                }
            }
        }
        guard let prov = CGDataProvider(data: Data(out) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 1, bitsPerPixel: 1, bytesPerRow: rowBytes,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                       provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    static func otsu(_ hist: [Int], total: Int) -> UInt8 {
        var sum = 0.0
        for i in 0..<256 { sum += Double(i * hist[i]) }
        var sumB = 0.0, wB = 0.0, best = 0.0, thr = 160
        for i in 0..<256 {
            wB += Double(hist[i]); if wB == 0 { continue }
            let wF = Double(total) - wB; if wF == 0 { break }
            sumB += Double(i * hist[i])
            let mB = sumB / wB, mF = (sum - sumB) / wF
            let between = wB * wF * (mB - mF) * (mB - mF)
            if between > best { best = between; thr = i }
        }
        return UInt8(min(210, max(90, thr)))
    }

    static func encode(_ img: CGImage, type: String, quality: Double?, dpi: Int) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, type as CFString, 1, nil) else { return nil }
        var props: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
        if let q = quality { props[kCGImageDestinationLossyCompressionQuality] = q }
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    static func makePage(_ src: CGImage, color: ColorKind, dpi: Int) -> PageData? {
        if color == .bw {
            guard let m = toMono(src) else { return nil }
            return PageData(width: m.width, height: m.height, dpi: dpi, jpeg: nil, mono: m, thumb: thumbnail(m))
        }
        guard let j = encode(src, type: "public.jpeg", quality: 0.8, dpi: dpi) else { return nil }
        return PageData(width: src.width, height: src.height, dpi: dpi, jpeg: j, mono: nil, thumb: thumbnail(src))
    }

    /// PDF: розмір сторінки відповідає реальному розміру скану (за DPI)
    static func writePDF(_ pages: [PageData], to url: URL) -> Bool {
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let meta: [CFString: Any] = [kCGPDFContextCreator: "Сканер", kCGPDFContextTitle: url.deletingPathExtension().lastPathComponent]
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, meta as CFDictionary) else { return false }
        var count = 0
        for p in pages {
            guard let img = p.pdfImage() else { continue }
            var r = CGRect(x: 0, y: 0,
                           width: CGFloat(p.width) * 72 / CGFloat(max(p.dpi, 1)),
                           height: CGFloat(p.height) * 72 / CGFloat(max(p.dpi, 1)))
            let boxData = NSData(bytes: &r, length: MemoryLayout<CGRect>.size)
            ctx.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
            ctx.interpolationQuality = .high
            ctx.draw(img, in: r)
            ctx.endPDFPage()
            count += 1
        }
        ctx.closePDF()
        return count > 0 && FileManager.default.fileExists(atPath: url.path)
    }

    /// Зображення: JPEG або PNG (чорно-біле — завжди PNG)
    static func writeImage(_ src: CGImage, color: ColorKind, format: ImageFormat, dpi: Int, folder: URL, name: String) -> (URL, NSImage)? {
        let img: CGImage = color == .bw ? (toMono(src) ?? src) : src
        let png = color == .bw || format == .png
        let url = uniqueURL(folder: folder, base: name, ext: png ? "png" : "jpg")
        guard let data = encode(img, type: png ? "public.png" : "public.jpeg", quality: png ? nil : 0.92, dpi: dpi) else { return nil }
        do { try data.write(to: url) } catch { return nil }
        return (url, thumbnail(img))
    }

    static func uniqueURL(folder: URL, base: String, ext: String) -> URL {
        var u = folder.appendingPathComponent("\(base).\(ext)")
        var i = 2
        while FileManager.default.fileExists(atPath: u.path) {
            u = folder.appendingPathComponent("\(base) (\(i)).\(ext)"); i += 1
        }
        return u
    }

    static func autoName() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm"
        return "Скан \(f.string(from: Date()))"
    }

    static func cleanName(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        var r = t
        for ext in [".pdf", ".jpg", ".jpeg", ".png"] where r.lowercased().hasSuffix(ext) { r = String(r.dropLast(ext.count)) }
        return r.isEmpty ? autoName() : r
    }
}

/// Перевірка збірки без сканера: ./Skaner --selftest
enum SelfTest {
    static func run() -> Bool {
        let w = 2480, h = 3508
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
        ctx.setFillColor(CGColor(red: 0.97, green: 0.96, blue: 0.93, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.15, alpha: 1))
        for i in 0..<40 { ctx.fill(CGRect(x: 200, y: 300 + i * 75, width: 1600 + (i % 5) * 80, height: 30)) }
        ctx.setFillColor(CGColor(red: 0.8, green: 0.1, blue: 0.1, alpha: 1)); ctx.fill(CGRect(x: 1800, y: 3000, width: 400, height: 300))
        guard let img = ctx.makeImage() else { return false }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("skaner-selftest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var ok = true
        var pages: [PageData] = []
        for c in ColorKind.allCases {
            guard let p = ImageTools.makePage(img, color: c, dpi: 300) else { print("page fail \(c)"); ok = false; continue }
            pages.append(p)
        }
        let pdf = dir.appendingPathComponent("test.pdf")
        if !ImageTools.writePDF(pages, to: pdf) { print("pdf fail"); ok = false }
        if let doc = CGPDFDocument(pdf as CFURL) {
            print("pdf pages: \(doc.numberOfPages)")
            if doc.numberOfPages != 3 { ok = false }
            if let pg = doc.page(at: 1) { print("page size pt: \(pg.getBoxRect(.mediaBox).size)") }
        } else { ok = false }
        for (c, f) in [(ColorKind.color, ImageFormat.jpeg), (.gray, .png), (.bw, .jpeg)] {
            if let res = ImageTools.writeImage(img, color: c, format: f, dpi: 300, folder: dir, name: "img") {
                let u = res.0
                print(u.lastPathComponent, (try? FileManager.default.attributesOfItem(atPath: u.path)[.size]) ?? "?")
            } else { print("image fail \(c)"); ok = false }
        }
        print("pdf size:", (try? FileManager.default.attributesOfItem(atPath: pdf.path)[.size]) ?? "?")
        print("name:", ImageTools.cleanName("  Наказ: 12/3.pdf "), ImageTools.autoName())
        try? FileManager.default.removeItem(at: dir)
        print(ok ? "selftest ok" : "selftest FAILED")
        return ok
    }
}
