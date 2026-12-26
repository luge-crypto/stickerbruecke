import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct BibliothekView: View {
    let zuTikTok: () -> Void

    @Environment(Bibliothek.self) private var bibliothek
    @State private var gewaehlt: Set<UUID> = []
    @State private var paketAuswahl: Auswahl?
    @State private var teilenAuswahl: Auswahl?
    @State private var grossansicht: Sticker?
    @State private var fotos: [PhotosPickerItem] = []
    @State private var zeigtFotos = false
    @State private var zeigtDateien = false
    @State private var zeigtHilfe = false
    @State private var fragtLoeschen = false

    struct Auswahl: Identifiable {
        let id = UUID()
        let sticker: [Sticker]
    }

    private var auswahl: [Sticker] { bibliothek.sticker.filter { gewaehlt.contains($0.id) } }

    var body: some View {
        NavigationStack {
            Group {
                if bibliothek.sticker.isEmpty { leer } else { raster }
            }
            .navigationTitle(gewaehlt.isEmpty ? "Sticker" : "\(gewaehlt.count) ausgewählt")
            .toolbar { werkzeuge }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !gewaehlt.isEmpty { aktionen }
            }
        }
        .sheet(item: $paketAuswahl) { PaketView(sticker: $0.sticker) }
        .sheet(item: $teilenAuswahl) { TeilenView(sticker: $0.sticker) }
        .sheet(item: $grossansicht) { GrossansichtView(sticker: $0) }
        .sheet(isPresented: $zeigtHilfe) { HilfeView() }
        .photosPicker(isPresented: $zeigtFotos, selection: $fotos, matching: .images,
                      preferredItemEncoding: .current)
        .onChange(of: fotos) { _, neue in
            guard !neue.isEmpty else { return }
            fotos = []
            Task { await importiere(neue) }
        }
        .fileImporter(isPresented: $zeigtDateien, allowedContentTypes: [.image, .mpeg4Movie],
                      allowsMultipleSelection: true) { ergebnis in
            if case .success(let urls) = ergebnis {
                Task { await bibliothek.importiere(dateien: urls) }
            }
        }
        .alert("Stickerbrücke", isPresented: Binding(
            get: { bibliothek.hinweis != nil }, set: { if !$0 { bibliothek.hinweis = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(bibliothek.hinweis ?? "")
        }
        .confirmationDialog("\(gewaehlt.count) Sticker löschen?", isPresented: $fragtLoeschen,
                            titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                bibliothek.loesche(gewaehlt)
                gewaehlt = []
            }
        } message: {
            Text("In WhatsApp und TikTok bleiben sie erhalten.")
        }
        #if DEBUG
        .task {
            // Bildschirmfoto der WhatsApp-Übergabe im Simulator
            guard ProcessInfo.processInfo.arguments.contains("-paket") else { return }
            try? await Task.sleep(for: .seconds(4))
            paketAuswahl = Auswahl(sticker: bibliothek.sticker)
        }
        #endif
    }

    // MARK: Bausteine

    private var leer: some View {
        ContentUnavailableView {
            Label("Noch keine Sticker", systemImage: "face.dashed")
        } description: {
            Text("Schick deine TikTok-Favoriten in einen Chat und hol sie von dort hierher.")
        } actions: {
            Button("TikTok öffnen", action: zuTikTok).buttonStyle(.borderedProminent)
            Button("So funktioniert es") { zeigtHilfe = true }
        }
    }

    private var raster: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 10)], spacing: 10) {
                ForEach(bibliothek.sticker) { sticker in
                    let istGewaehlt = gewaehlt.contains(sticker.id)
                    Button {
                        if istGewaehlt { gewaehlt.remove(sticker.id) } else { gewaehlt.insert(sticker.id) }
                    } label: {
                        Kachel(gewaehlt: istGewaehlt, animiert: sticker.animiert) {
                            if let bild = bibliothek.vorschaubild(sticker) {
                                Image(uiImage: bild).resizable().scaledToFit()
                            } else {
                                Image(systemName: "photo").foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(sticker.animiert ? "Animierter Sticker" : "Sticker")
                    .accessibilityAddTraits(istGewaehlt ? .isSelected : [])
                    .contextMenu {
                        Button("Groß ansehen", systemImage: "eye") { grossansicht = sticker }
                        Button("Teilen", systemImage: "square.and.arrow.up") {
                            teilenAuswahl = Auswahl(sticker: [sticker])
                        }
                        Button("Löschen", systemImage: "trash", role: .destructive) {
                            gewaehlt = [sticker.id]
                            fragtLoeschen = true
                        }
                    }
                }
            }
            .padding()
        }
    }

    private var aktionen: some View {
        HStack(spacing: 10) {
            Button {
                paketAuswahl = Auswahl(sticker: auswahl)
            } label: {
                Text("Zu WhatsApp").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button {
                teilenAuswahl = Auswahl(sticker: auswahl)
            } label: {
                Text("Andere App").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button("Löschen", systemImage: "trash", role: .destructive) { fragtLoeschen = true }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .padding()
        .background(.bar)
    }

    @ToolbarContentBuilder
    private var werkzeuge: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if !bibliothek.sticker.isEmpty {
                Button(gewaehlt.isEmpty ? "Alle wählen" : "Abwählen") {
                    gewaehlt = gewaehlt.isEmpty ? Set(bibliothek.sticker.map(\.id)) : []
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Hinzufügen", systemImage: "plus") {
                Button("Aus TikTok", systemImage: "square.and.arrow.down", action: zuTikTok)
                Button("Aus Fotos", systemImage: "photo.on.rectangle") { zeigtFotos = true }
                Button("Aus Dateien", systemImage: "folder") { zeigtDateien = true }
                Button("Aus Zwischenablage", systemImage: "doc.on.clipboard") {
                    Task { await ausZwischenablage() }
                }
                Divider()
                Button("Anleitung", systemImage: "questionmark.circle") { zeigtHilfe = true }
            }
        }
    }

    // MARK: Importieren

    private func importiere(_ auswahl: [PhotosPickerItem]) async {
        var inhalte: [Data] = []
        for eintrag in auswahl {
            if let daten = try? await eintrag.loadTransferable(type: Data.self) { inhalte.append(daten) }
        }
        await bibliothek.importiere(inhalte, erwartet: auswahl.count)
    }

    private func ausZwischenablage() async {
        let ablage = UIPasteboard.general
        let typen = [UTType.gif, .webP, .png, .jpeg].map(\.identifier)
        let gefunden = typen.lazy.compactMap { ablage.data(forPasteboardType: $0) }.first
        guard let daten = gefunden ?? ablage.image?.pngData() else {
            bibliothek.hinweis = "In der Zwischenablage liegt kein Bild."
            return
        }
        await bibliothek.importiere([daten], erwartet: 1)
    }
}

/// Quadratische Kachel mit Auswahlhaken und Kennzeichen für Animationen
struct Kachel<Inhalt: View>: View {
    let gewaehlt: Bool
    var animiert = false
    @ViewBuilder let inhalt: Inhalt

    var body: some View {
        inhalt
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(8)
            .aspectRatio(1, contentMode: .fit)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.accentColor, lineWidth: gewaehlt ? 3 : 0)
            }
            .overlay(alignment: .bottomTrailing) {
                if gewaehlt {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.accentColor)
                        .font(.title3)
                        .padding(5)
                }
            }
            .overlay(alignment: .topLeading) {
                if animiert {
                    Text("GIF")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.regularMaterial, in: .capsule)
                        .padding(5)
                }
            }
            .contentShape(.rect)
    }
}

struct GrossansichtView: View {
    let sticker: Sticker

    @Environment(Bibliothek.self) private var bibliothek
    @State private var bild: UIImage?

    var body: some View {
        Group {
            if let bild { Bewegtbild(bild: bild) } else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .task {
            guard let daten = try? bibliothek.original(sticker) else { return }
            bild = await Task.detached { try? await Bildfolge.lade(daten).vorschau() }.value
        }
    }
}

/// SwiftUI spielt animierte UIImages nicht ab, UIImageView schon
private struct Bewegtbild: UIViewRepresentable {
    let bild: UIImage

    func makeUIView(context: Context) -> UIImageView {
        let ansicht = UIImageView()
        ansicht.contentMode = .scaleAspectFit
        ansicht.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        ansicht.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return ansicht
    }

    func updateUIView(_ uiView: UIImageView, context: Context) { uiView.image = bild }
}
