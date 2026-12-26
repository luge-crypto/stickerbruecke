import CryptoKit
import Foundation
import Observation
import UIKit

/// Alle importierten Sticker. Originale liegen im App-Ordner, das Verzeichnis daneben als JSON.
@MainActor
@Observable
final class Bibliothek {
    private(set) var sticker: [Sticker] = []
    var hinweis: String?

    @ObservationIgnored private let ordner: URL
    @ObservationIgnored private let vorschauen = NSCache<NSString, UIImage>()

    enum Ergebnis {
        case neu, doppelt, unlesbar
    }

    init(ordner: URL? = nil) {
        self.ordner = ordner ?? URL.applicationSupportDirectory.appending(path: "Sticker")
        try? FileManager.default.createDirectory(at: self.ordner, withIntermediateDirectories: true)
        if let daten = try? Data(contentsOf: verzeichnis),
           let gelesen = try? JSONDecoder().decode([Sticker].self, from: daten) {
            sticker = gelesen
        }
    }

    private var verzeichnis: URL { ordner.appending(path: "verzeichnis.json") }

    func adresse(_ sticker: Sticker) -> URL { ordner.appending(path: sticker.datei) }

    func original(_ sticker: Sticker) throws -> Data { try Data(contentsOf: adresse(sticker)) }

    func kennt(tiktokID: String) -> Bool {
        sticker.contains { $0.tiktokID == tiktokID }
    }

    func vorschaubild(_ sticker: Sticker) -> UIImage? {
        let name = sticker.id.uuidString as NSString
        if let bild = vorschauen.object(forKey: name) { return bild }
        guard let bild = UIImage(contentsOfFile: vorschauAdresse(sticker.id).path) else { return nil }
        vorschauen.setObject(bild, forKey: name)
        return bild
    }

    private func vorschauAdresse(_ id: UUID) -> URL {
        ordner.appending(path: "\(id.uuidString)-vorschau.png")
    }

    // MARK: Hinzufügen und löschen

    @discardableResult
    func fuegeHinzu(_ daten: Data, tiktokID: String? = nil) async -> Ergebnis {
        let pruefsumme = SHA256.hash(data: daten).map { String(format: "%02x", $0) }.joined()
        if sticker.contains(where: { $0.pruefsumme == pruefsumme }) { return .doppelt }

        let geprueft = try? await Task.detached(priority: .userInitiated) { () async throws -> (Bool, Data)? in
            // Zwei Bilder reichen, um eine Animation zu erkennen
            let folge = try await Bildfolge.lade(daten, maxBilder: 2)
            guard let vorschau = folge.quadrat(kante: 240) else { return nil }
            return (folge.anzahl > 1, vorschau)
        }.value
        guard let (animiert, vorschau) = geprueft else { return .unlesbar }
        // Während des Lesens kann derselbe Sticker schon angekommen sein
        if sticker.contains(where: { $0.pruefsumme == pruefsumme }) { return .doppelt }

        let id = UUID()
        let neuer = Sticker(
            id: id, datei: "\(id.uuidString).\(Dateiart(daten).endung)", animiert: animiert,
            pruefsumme: pruefsumme, tiktokID: tiktokID, hinzugefuegt: Date()
        )
        do {
            try daten.write(to: adresse(neuer), options: .atomic)
            try vorschau.write(to: vorschauAdresse(id), options: .atomic)
        } catch {
            return .unlesbar
        }
        sticker.insert(neuer, at: 0)
        sichern()
        return .neu
    }

    func importiere(dateien: [URL]) async {
        var inhalte: [Data] = []
        for url in dateien {
            let geschuetzt = url.startAccessingSecurityScopedResource()
            if let daten = try? Data(contentsOf: url) { inhalte.append(daten) }
            if geschuetzt { url.stopAccessingSecurityScopedResource() }
            // Über „Öffnen mit“ legt iOS eine Kopie ab, die danach niemand mehr braucht
            if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
        }
        await importiere(inhalte, erwartet: dateien.count)
    }

    func importiere(_ inhalte: [Data], erwartet: Int) async {
        var neu = 0, doppelt = 0
        for daten in inhalte {
            switch await fuegeHinzu(daten) {
            case .neu: neu += 1
            case .doppelt: doppelt += 1
            case .unlesbar: break
            }
        }
        hinweis = Self.zusammenfassung(neu: neu, doppelt: doppelt, fehler: erwartet - neu - doppelt)
    }

    static func zusammenfassung(neu: Int, doppelt: Int, fehler: Int) -> String {
        var teile = ["\(neu) Sticker importiert"]
        if doppelt > 0 { teile.append("\(doppelt) schon vorhanden") }
        if fehler > 0 { teile.append("\(fehler) nicht lesbar") }
        return teile.joined(separator: ", ") + "."
    }

    func loesche(_ ids: Set<UUID>) {
        for eintrag in sticker where ids.contains(eintrag.id) {
            try? FileManager.default.removeItem(at: adresse(eintrag))
            try? FileManager.default.removeItem(at: vorschauAdresse(eintrag.id))
        }
        sticker.removeAll { ids.contains($0.id) }
        sichern()
    }

    private func sichern() {
        do {
            try JSONEncoder().encode(sticker).write(to: verzeichnis, options: .atomic)
        } catch {
            hinweis = "Die Sticker-Liste konnte nicht gespeichert werden: \(error.localizedDescription)"
        }
    }
}

#if DEBUG
extension Bibliothek {
    /// Füllt die App für Bildschirmfotos im Simulator, Start mit -beispiele
    func ladeBeispiele() async {
        guard sticker.isEmpty else { return }
        let motive = ["🐸", "🦊", "🍕", "🔥", "🫠", "💀", "🦄", "🍉", "🥲", "👾", "🐧"]
        for motiv in motive {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = false
            let groesse = CGSize(width: 360, height: 360)
            let png = UIGraphicsImageRenderer(size: groesse, format: format).pngData { _ in
                (motiv as NSString).draw(
                    at: CGPoint(x: 20, y: 0), withAttributes: [.font: UIFont.systemFont(ofSize: 280)]
                )
            }
            await fuegeHinzu(png)
        }
    }
}
#endif
