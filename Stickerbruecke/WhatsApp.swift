import Foundation
import UIKit
import WebPKern

/// Sticker in der Form, die WhatsApp annimmt: WebP, 512 x 512, unter dem Größenlimit
struct WhatsAppSticker: Sendable {
    let daten: Data
    let animiert: Bool

    static let limitStatisch = 100 * 1024
    static let limitAnimiert = 500 * 1024
    static let laengsteAnimation = 10_000

    static func erzeuge(aus original: Data) async throws -> WhatsAppSticker {
        if let fertig = unveraendert(original) { return fertig }
        let folge = try await Bildfolge.lade(original)
        var quelle = folge.roh
        var ergebnis = wk_result()
        // folge muss bis zum Ende der Umwandlung leben, ihr gehört der Speicher von quelle
        let status = withExtendedLifetime(folge) {
            wk_encode_sticker(
                &quelle, Int32(Bildfolge.kante), limitStatisch, limitAnimiert,
                Int32(laengsteAnimation), &ergebnis
            )
        }
        defer { wk_result_free(&ergebnis) }
        guard status == 0, let inhalt = ergebnis.data else {
            throw status == 4 ? StickerFehler.zuGross : StickerFehler.kodierung
        }
        return WhatsAppSticker(
            daten: Data(bytes: inhalt, count: ergebnis.size), animiert: ergebnis.frames > 1
        )
    }

    /// Passt das Original schon, wird es nicht neu komprimiert
    private static func unveraendert(_ daten: Data) -> WhatsAppSticker? {
        guard Dateiart(daten) == .webp else { return nil }
        var info = wk_info()
        let status: Int32 = daten.withUnsafeBytes { (puffer: UnsafeRawBufferPointer) -> Int32 in
            guard let start = puffer.bindMemory(to: UInt8.self).baseAddress else { return -1 }
            return wk_webp_info(start, puffer.count, &info)
        }
        guard status == 0, info.width == 512, info.height == 512 else { return nil }
        if info.frames == 1 {
            return daten.count <= limitStatisch ? WhatsAppSticker(daten: daten, animiert: false) : nil
        }
        guard daten.count <= limitAnimiert, info.min_frame_ms >= 8,
              Int(info.duration_ms) <= laengsteAnimation else { return nil }
        return WhatsAppSticker(daten: daten, animiert: true)
    }
}

struct WhatsAppPaket: Identifiable, Sendable {
    let id = UUID()
    var name: String
    let animiert: Bool
    let sticker: [WhatsAppSticker]
    /// PNG mit 96 x 96 Pixeln für die Sticker-Leiste
    let symbol: Data

    var groesse: Int { sticker.reduce(symbol.count) { $0 + $1.daten.count } }

    /// Aufbau laut https://github.com/WhatsApp/stickers/tree/main/iOS
    func json() throws -> Data {
        var inhalt: [String: Any] = [
            "identifier": id.uuidString,
            "name": String(name.prefix(128)),
            "publisher": "Stickerbrücke",
            "tray_image": symbol.base64EncodedString(),
            "stickers": sticker.map { einzeln -> [String: Any] in
                ["image_data": einzeln.daten.base64EncodedString(), "emojis": ["😀"]]
            }
        ]
        if animiert { inhalt["animated_sticker_pack"] = true }
        return try JSONSerialization.data(withJSONObject: inhalt)
    }
}

@MainActor
enum WhatsApp {
    private static let ablageTyp = "net.whatsapp.third-party.sticker-pack"

    static var istInstalliert: Bool {
        guard let url = URL(string: "whatsapp://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    /// Legt das Paket in die Zwischenablage und öffnet WhatsApp, das es dort abholt.
    static func uebergib(_ paket: WhatsAppPaket) async throws -> Bool {
        let daten = try await Task.detached(priority: .userInitiated) { try paket.json() }.value
        UIPasteboard.general.setItems(
            [[ablageTyp: daten]],
            options: [.localOnly: true, .expirationDate: Date(timeIntervalSinceNow: 60)]
        )
        guard let url = URL(string: "whatsapp://stickerPack") else { return false }
        return await UIApplication.shared.open(url)
    }
}
