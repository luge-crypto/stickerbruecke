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
