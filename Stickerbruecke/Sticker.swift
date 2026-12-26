import Foundation

struct Sticker: Codable, Identifiable, Hashable {
    let id: UUID
    /// Dateiname im Sticker-Ordner, unverändertes Original
    let datei: String
    let animiert: Bool
    /// Prüfsumme des Originals, damit nichts doppelt landet
    let pruefsumme: String
    /// Kennung aus der TikTok-Adresse, falls der Sticker von dort kommt
    let tiktokID: String?
    let hinzugefuegt: Date
}

/// Verteilt Sticker auf WhatsApp-Pakete. WhatsApp verlangt 3 bis 30 Sticker je Paket.
enum Paketplaner {
    static let kleinstes = 3
    static let groesstes = 30

    static func verteile<T>(_ liste: [T]) -> [[T]] {
        guard !liste.isEmpty else { return [] }
        if liste.count < kleinstes {
            // Zu wenige: mit Wiederholungen auf drei auffüllen
            return [(0..<kleinstes).map { liste[$0 % liste.count] }]
        }
        var pakete: [[T]] = stride(from: 0, to: liste.count, by: groesstes).map { start in
            Array(liste[start..<min(start + groesstes, liste.count)])
        }
        // Bleiben am Ende nur ein oder zwei übrig, gibt das vorletzte Paket welche ab
        let letztes = pakete.count - 1
        let fehlen = kleinstes - pakete[letztes].count
        if letztes > 0, fehlen > 0 {
            let abgabe = Array(pakete[letztes - 1].suffix(fehlen))
            pakete[letztes - 1].removeLast(fehlen)
            pakete[letztes].insert(contentsOf: abgabe, at: 0)
        }
        return pakete
    }
}
