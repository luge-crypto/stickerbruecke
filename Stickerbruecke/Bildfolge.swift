import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers
import WebPKern

enum StickerFehler: LocalizedError {
    case unlesbar
    case zuGross
    case kodierung

    var errorDescription: String? {
        switch self {
        case .unlesbar: return "Die Datei ist kein lesbares Bild."
        case .zuGross: return "Der Sticker passt nicht unter das WhatsApp-Limit."
        case .kodierung: return "Der Sticker ließ sich nicht umwandeln."
        }
    }
}

enum Dateiart {
    case webp, gif, png, jpeg, video, anderes

    init(_ daten: Data) {
        let kopf = [UInt8](daten.prefix(12))
        func beginnt(_ text: String, ab stelle: Int = 0) -> Bool {
            let muster = Array(text.utf8)
            guard kopf.count >= stelle + muster.count else { return false }
            return Array(kopf[stelle..<(stelle + muster.count)]) == muster
        }
        if beginnt("RIFF"), beginnt("WEBP", ab: 8) {
            self = .webp
        } else if beginnt("GIF8") {
            self = .gif
        } else if beginnt("PNG", ab: 1) {
            self = .png
        } else if kopf.starts(with: [0xFF, 0xD8]) {
            self = .jpeg
        } else if beginnt("ftyp", ab: 4), !beginnt("hei", ab: 8), !beginnt("mif", ab: 8), !beginnt("avi", ab: 8) {
            self = .video
        } else {
            self = .anderes
        }
    }

    var endung: String {
        switch self {
        case .webp: return "webp"
        case .gif: return "gif"
        case .png: return "png"
        case .jpeg: return "jpg"
        case .video: return "mp4"
        case .anderes: return "bild"
        }
    }
}

/// Einzelbilder eines Stickers als RGBA. Gehört der C-Bibliothek, wird beim Freigeben aufgeräumt.
final class Bildfolge: @unchecked Sendable {
    fileprivate(set) var roh = wk_anim()

    static let kante = 512
    private static let speicherlimit = 220_000_000

    deinit {
        wk_anim_free(&roh)
    }

    var anzahl: Int { Int(roh.frame_count) }
    var breite: Int { Int(roh.width) }
    var hoehe: Int { Int(roh.height) }

    var gesamtdauer: TimeInterval {
        (0..<anzahl).reduce(0) { $0 + bilddauer($1) }
    }

    /// Sekunden. Zeiten bis 10 ms gelten wie im Browser als 100 ms.
    private func bilddauer(_ index: Int) -> TimeInterval {
        let millisekunden = Int(roh.durations_ms?[index] ?? 0)
        return Double(millisekunden <= 10 ? 100 : max(20, millisekunden)) / 1000
    }

    private init() {}

    private init(breite: Int, hoehe: Int, anzahl: Int) throws {
        guard wk_anim_alloc(&roh, Int32(breite), Int32(hoehe), Int32(anzahl)) == 0 else {
            throw StickerFehler.unlesbar
        }
    }

    // MARK: Lesen

    /// - Parameter maxBilder: 1 reicht für eine Vorschau
    static func lade(_ daten: Data, maxBilder: Int = 200) async throws -> Bildfolge {
        switch Dateiart(daten) {
        case .webp: return try ladeWebP(daten, maxBilder: maxBilder)
        case .video: return try await ladeVideo(daten, maxBilder: maxBilder)
        default: return try ladeBild(daten, maxBilder: maxBilder)
        }
    }

    private static func ladeWebP(_ daten: Data, maxBilder: Int) throws -> Bildfolge {
        let folge = Bildfolge()
        let status: Int32 = daten.withUnsafeBytes { (puffer: UnsafeRawBufferPointer) -> Int32 in
            guard let start = puffer.bindMemory(to: UInt8.self).baseAddress else { return -1 }
            var info = wk_info()
            guard wk_webp_info(start, puffer.count, &info) == 0 else { return -1 }
            let jeBild = max(1, Int(info.width) * Int(info.height) * 4)
            let grenze = max(1, min(maxBilder, speicherlimit / jeBild))
            return wk_decode_webp(start, puffer.count, Int32(grenze), &folge.roh)
        }
        guard status == 0 else { throw StickerFehler.unlesbar }
        return folge
    }

    private static func ladeBild(_ daten: Data, maxBilder: Int) throws -> Bildfolge {
        guard let quelle = CGImageSourceCreateWithData(daten as CFData, nil) else {
            throw StickerFehler.unlesbar
        }
        let typ = CGImageSourceGetType(quelle) as String?
        let kannAnimieren = typ == UTType.gif.identifier || typ == UTType.png.identifier
        let vorhanden = CGImageSourceGetCount(quelle)
        guard vorhanden > 0 else { throw StickerFehler.unlesbar }

        guard kannAnimieren, vorhanden > 1 else {
            // Fotos drehen und verkleinern, bevor sie viel Speicher belegen
            let optionen: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: kante
            ]
            guard let bild = CGImageSourceCreateThumbnailAtIndex(quelle, 0, optionen as CFDictionary) else {
                throw StickerFehler.unlesbar
            }
            return try ausBildern([bild], dauern: [0])
        }

        guard let erstes = CGImageSourceCreateImageAtIndex(quelle, 0, nil) else {
            throw StickerFehler.unlesbar
        }
        let anzahl = min(vorhanden, maxBilder)
        let (breite, hoehe) = eingepasst(erstes.width, erstes.height)
        let folge = try Bildfolge(breite: breite, hoehe: hoehe, anzahl: anzahl)
        for index in 0..<anzahl {
            // autoreleasepool hält den Speicherbedarf bei langen GIFs klein
            autoreleasepool {
                if let bild = CGImageSourceCreateImageAtIndex(quelle, index, nil) {
                    folge.zeichne(bild, an: index)
                }
            }
            folge.roh.durations_ms?[index] = dauer(quelle, index)
        }
        return folge
    }

    private static func dauer(_ quelle: CGImageSource, _ index: Int) -> Int32 {
        guard let alle = CGImageSourceCopyPropertiesAtIndex(quelle, index, nil) as? [CFString: Any] else {
            return 100
        }
        let gif = alle[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let png = alle[kCGImagePropertyPNGDictionary] as? [CFString: Any]
        let sekunden = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double)
            ?? (png?[kCGImagePropertyAPNGUnclampedDelayTime] as? Double)
            ?? (png?[kCGImagePropertyAPNGDelayTime] as? Double)
            ?? 0.1
        return Int32((max(0, min(sekunden, 10)) * 1000).rounded())
    }

    private static func ladeVideo(_ daten: Data, maxBilder: Int) async throws -> Bildfolge {
        let datei = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mp4")
        try daten.write(to: datei)
        defer { try? FileManager.default.removeItem(at: datei) }

        let video = AVURLAsset(url: datei)
        let laenge = try await video.load(.duration).seconds
        guard laenge.isFinite, laenge > 0 else { throw StickerFehler.unlesbar }

        let zieher = AVAssetImageGenerator(asset: video)
        zieher.appliesPreferredTrackTransform = true
        zieher.maximumSize = CGSize(width: kante, height: kante)
        zieher.requestedTimeToleranceBefore = .zero
        zieher.requestedTimeToleranceAfter = .zero

        let proSekunde = 12.0
        let anzahl = max(1, min(Int(min(laenge, 10) * proSekunde), maxBilder))
        var bilder: [CGImage] = []
        for index in 0..<anzahl {
            let zeit = CMTime(seconds: Double(index) / proSekunde, preferredTimescale: 600)
            if let ergebnis = try? await zieher.image(at: zeit) {
                bilder.append(ergebnis.image)
            }
        }
        return try ausBildern(bilder, dauern: bilder.map { _ in Int32(1000 / proSekunde) })
    }

    private static func ausBildern(_ bilder: [CGImage], dauern: [Int32]) throws -> Bildfolge {
        guard let erstes = bilder.first else { throw StickerFehler.unlesbar }
        let (breite, hoehe) = eingepasst(erstes.width, erstes.height)
        let folge = try Bildfolge(breite: breite, hoehe: hoehe, anzahl: bilder.count)
        for (index, bild) in bilder.enumerated() {
            folge.zeichne(bild, an: index)
            folge.roh.durations_ms?[index] = dauern[index]
        }
        return folge
    }

    private static func eingepasst(_ breite: Int, _ hoehe: Int) -> (Int, Int) {
        let laengste = max(breite, hoehe, 1)
        guard laengste > kante else { return (max(1, breite), max(1, hoehe)) }
        return (max(1, breite * kante / laengste), max(1, hoehe * kante / laengste))
    }

    private func zeichne(_ bild: CGImage, an index: Int) {
        let jeBild = breite * hoehe * 4
        guard let anfang = roh.rgba,
              let farbraum = CGColorSpace(name: CGColorSpace.sRGB) else { return }
        let ziel = anfang + jeBild * index
        guard let kontext = CGContext(
            data: ziel, width: breite, height: hoehe, bitsPerComponent: 8, bytesPerRow: breite * 4,
            space: farbraum, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        kontext.interpolationQuality = .high
        kontext.draw(bild, in: CGRect(x: 0, y: 0, width: breite, height: hoehe))
        kontext.flush()
        wk_unpremultiply(ziel, breite * hoehe)
    }

    // MARK: Ausgeben

    func bild(_ index: Int) -> CGImage? {
        let jeBild = breite * hoehe * 4
        guard index >= 0, index < anzahl, let anfang = roh.rgba,
              let farbraum = CGColorSpace(name: CGColorSpace.sRGB),
              let quelle = CGDataProvider(data: Data(bytes: anfang + jeBild * index, count: jeBild) as CFData)
        else { return nil }
        return CGImage(
            width: breite, height: hoehe, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: breite * 4, space: farbraum,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: quelle, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    /// Bild für die Anzeige, bei Animationen abspielbar
    func vorschau() -> UIImage? {
        let bilder = (0..<anzahl).compactMap { bild($0).map { UIImage(cgImage: $0) } }
        guard bilder.count > 1 else { return bilder.first }
        return UIImage.animatedImage(with: bilder, duration: gesamtdauer)
    }

    /// Quadratisches PNG, Motiv eingepasst
    func quadrat(kante: Int) -> Data? {
        guard let motiv = bild(0) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let flaeche = CGSize(width: kante, height: kante)
        return UIGraphicsImageRenderer(size: flaeche, format: format).pngData { _ in
            let faktor = Double(kante) / Double(max(breite, hoehe))
            let groesse = CGSize(width: Double(breite) * faktor, height: Double(hoehe) * faktor)
            let ecke = CGPoint(
                x: (flaeche.width - groesse.width) / 2, y: (flaeche.height - groesse.height) / 2
            )
            UIImage(cgImage: motiv).draw(in: CGRect(origin: ecke, size: groesse))
        }
    }

    func png() -> Data? {
        bild(0).flatMap { UIImage(cgImage: $0).pngData() }
    }

    func gif() -> Data? {
        let ausgabe = NSMutableData()
        guard let ziel = CGImageDestinationCreateWithData(
            ausgabe, UTType.gif.identifier as CFString, anzahl, nil
        ) else { return nil }
        let schleife = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]
        CGImageDestinationSetProperties(ziel, schleife as CFDictionary)
        for index in 0..<anzahl {
            guard let einzelbild = bild(index) else { continue }
            let zeit = [kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: bilddauer(index)
            ]]
            CGImageDestinationAddImage(ziel, einzelbild, zeit as CFDictionary)
        }
        return CGImageDestinationFinalize(ziel) ? ausgabe as Data : nil
    }
}
