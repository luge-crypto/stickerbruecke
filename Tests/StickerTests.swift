import ImageIO
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import Stickerbruecke

final class PaketplanerTests: XCTestCase {
    func testGroessenBleibenZwischenDreiUndDreissig() {
        for anzahl in 1...200 {
            let pakete = Paketplaner.verteile(Array(0..<anzahl))
            XCTAssertTrue(pakete.allSatisfy { (3...30).contains($0.count) }, "Anzahl \(anzahl)")
            XCTAssertEqual(Set(pakete.flatMap { $0 }), Set(0..<anzahl), "Anzahl \(anzahl)")
            if anzahl >= 3 { XCTAssertEqual(pakete.flatMap { $0 }, Array(0..<anzahl)) }
        }
        XCTAssertTrue(Paketplaner.verteile([Int]()).isEmpty)
    }
}

final class UmwandlungTests: XCTestCase {
    private func bild(_ groesse: CGSize, stelle: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: groesse, format: format).image { kontext in
            UIColor.orange.setFill()
            kontext.cgContext.fillEllipse(in: CGRect(x: stelle, y: 20, width: 80, height: 80))
        }
    }

    private func gif(bilder: Int) throws -> Data {
        let daten = NSMutableData()
        let ziel = try XCTUnwrap(CGImageDestinationCreateWithData(
            daten, UTType.gif.identifier as CFString, bilder, nil
        ))
        for index in 0..<bilder {
            let motiv = try XCTUnwrap(bild(CGSize(width: 300, height: 150), stelle: CGFloat(index * 10)).cgImage)
            let zeit = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.08]]
            CGImageDestinationAddImage(ziel, motiv, zeit as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(ziel))
        return daten as Data
    }

    func testStatischerSticker() async throws {
        let png = try XCTUnwrap(bild(CGSize(width: 900, height: 300), stelle: 40).pngData())
        let sticker = try await WhatsAppSticker.erzeuge(aus: png)
        XCTAssertFalse(sticker.animiert)
        XCTAssertLessThanOrEqual(sticker.daten.count, WhatsAppSticker.limitStatisch)
        let folge = try await Bildfolge.lade(sticker.daten)
        XCTAssertEqual([folge.breite, folge.hoehe, folge.anzahl], [512, 512, 1])
    }

    func testAnimierterSticker() async throws {
        let sticker = try await WhatsAppSticker.erzeuge(aus: gif(bilder: 12))
        XCTAssertTrue(sticker.animiert)
        XCTAssertLessThanOrEqual(sticker.daten.count, WhatsAppSticker.limitAnimiert)
        let folge = try await Bildfolge.lade(sticker.daten)
        XCTAssertEqual([folge.breite, folge.hoehe, folge.anzahl], [512, 512, 12])
        XCTAssertEqual(folge.gesamtdauer, 0.96, accuracy: 0.05)

        // Rückweg für andere Apps
        let zurueck = try XCTUnwrap(folge.gif())
        XCTAssertEqual(Dateiart(zurueck), .gif)
        let anzahl = try await Bildfolge.lade(zurueck).anzahl
        XCTAssertEqual(anzahl, 12)
    }

    func testMuellWirdAbgelehnt() async {
        do {
            _ = try await WhatsAppSticker.erzeuge(aus: Data("kein Bild".utf8))
            XCTFail("Hätte scheitern müssen")
        } catch {}
    }

    func testPaketEnthaeltPflichtfelder() async throws {
        let png = try XCTUnwrap(bild(CGSize(width: 200, height: 200), stelle: 10).pngData())
        let sticker = try await WhatsAppSticker.erzeuge(aus: png)
        let folge = try await Bildfolge.lade(png)
        let symbol = try XCTUnwrap(folge.quadrat(kante: 96))
        XCTAssertLessThanOrEqual(symbol.count, 50 * 1024)

        let paket = WhatsAppPaket(name: "Test", animiert: false, sticker: [sticker, sticker, sticker], symbol: symbol)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: paket.json()) as? [String: Any])
        for feld in ["identifier", "name", "publisher", "tray_image", "stickers"] {
            XCTAssertNotNil(json[feld], feld)
        }
        XCTAssertEqual((json["stickers"] as? [Any])?.count, 3)
    }
}

@MainActor
final class BibliothekTests: XCTestCase {
    func testDoppelteWerdenErkanntUndGespeichert() async throws {
        let ordner = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: ordner) }
        let png = try XCTUnwrap(UIImage(systemName: "star.fill")?.pngData())

        let bibliothek = Bibliothek(ordner: ordner)
        let erster = await bibliothek.fuegeHinzu(png, tiktokID: "/a")
        let zweiter = await bibliothek.fuegeHinzu(png)
        XCTAssertEqual(erster, .neu)
        XCTAssertEqual(zweiter, .doppelt)

        let neuGeladen = Bibliothek(ordner: ordner)
        XCTAssertEqual(neuGeladen.sticker.count, 1)
        XCTAssertTrue(neuGeladen.kennt(tiktokID: "/a"))
        XCTAssertNotNil(neuGeladen.vorschaubild(neuGeladen.sticker[0]))
        neuGeladen.loesche([neuGeladen.sticker[0].id])
        XCTAssertTrue(Bibliothek(ordner: ordner).sticker.isEmpty)
    }

    func testSammlerSkriptLiegtInDerApp() {
        XCTAssertNotNil(Bundle.main.url(forResource: "sammler", withExtension: "js"))
    }
}
