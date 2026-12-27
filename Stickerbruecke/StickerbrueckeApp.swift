import SwiftUI

@main
struct StickerbrueckeApp: App {
    @State private var bibliothek = Bibliothek()
    @State private var sammler = TikTokSammler()
    @State private var reiter = Reiter.sticker

    enum Reiter: Hashable {
        case sticker, tiktok
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $reiter) {
                BibliothekView(zuTikTok: { reiter = .tiktok })
                    .tabItem { Label("Sticker", systemImage: "face.smiling") }
                    .tag(Reiter.sticker)
                TikTokView(sammler: sammler, zurBibliothek: { reiter = .sticker })
                    .tabItem { Label("TikTok", systemImage: "square.and.arrow.down") }
                    .tag(Reiter.tiktok)
            }
            .environment(bibliothek)
            .tint(.marke)
            .onOpenURL { url in
                reiter = .sticker
                Task { await bibliothek.importiere(dateien: [url]) }
            }
            .task {
                #if DEBUG
                let argumente = ProcessInfo.processInfo.arguments
                if argumente.contains("-tiktok") { reiter = .tiktok }
                if argumente.contains("-beispiele") {
                    await bibliothek.ladeBeispiele()
                }
                #endif
            }
        }
    }
}

extension ShapeStyle where Self == Color {
    /// Hausfarbe, passend zum App-Symbol
    static var marke: Color { Color(uiColor: .marke) }
}

extension UIColor {
    static let marke = UIColor { merkmale in
        merkmale.userInterfaceStyle == .dark
            ? UIColor(red: 0.93, green: 0.45, blue: 0.24, alpha: 1)
            : UIColor(red: 0.76, green: 0.27, blue: 0.09, alpha: 1)
    }
}
