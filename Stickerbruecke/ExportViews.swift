import SwiftUI
import UIKit

/// Wandelt die Auswahl um und übergibt sie paketweise an WhatsApp.
struct PaketView: View {
    let sticker: [Sticker]

    @Environment(Bibliothek.self) private var bibliothek
    @Environment(\.dismiss) private var schliessen
    @State private var name = "TikTok Favoriten"
    @State private var pakete: [WhatsAppPaket] = []
    @State private var erledigt = 0
    @State private var fertig = false
    @State private var fehlgeschlagen = 0
    @State private var aufgefuellt = false
    @State private var uebergeben: Set<UUID> = []
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Name in WhatsApp") {
                    TextField("Name", text: $name).submitLabel(.done)
                }
                if fertig {
                    paketliste
                } else {
                    Section {
                        ProgressView(value: Double(erledigt), total: Double(max(1, sticker.count))) {
                            Text("Bereite \(erledigt) von \(sticker.count) vor").monospacedDigit()
                        }
                    }
                }
            }
            .navigationTitle("Zu WhatsApp")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { schliessen() } }
            }
            .alert("Das hat nicht geklappt", isPresented: Binding(
                get: { problem != nil }, set: { if !$0 { problem = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem ?? "")
            }
        }
        .task { await vorbereiten() }
    }

    @ViewBuilder
    private var paketliste: some View {
        Section {
            ForEach(Array(pakete.enumerated()), id: \.element.id) { index, paket in
                HStack(spacing: 12) {
                    if let symbol = UIImage(data: paket.symbol) {
                        Image(uiImage: symbol).resizable().scaledToFit().frame(width: 40, height: 40)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(paketname(index))
                        Text(beschreibung(paket)).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if uebergeben.contains(paket.id) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .accessibilityLabel("An WhatsApp übergeben")
                    }
                    Button("Öffnen") { Task { await uebergib(index) } }
                        .buttonStyle(.bordered)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if pakete.count > 1 {
                    Text("WhatsApp nimmt nur ein Paket auf einmal an und mischt bewegte nicht mit festen "
                        + "Stickern. Tippe die Pakete nacheinander an.")
                }
                if aufgefuellt {
                    Text("Ein Paket braucht mindestens drei Sticker. Fehlende sind mit Wiederholungen aufgefüllt.")
                }
                if fehlgeschlagen > 0 {
                    Text("Nicht umwandelbar und deshalb nicht dabei: \(fehlgeschlagen) Sticker.")
                }
            }
        }
    }

    private func paketname(_ index: Int) -> String {
        let sauber = name.trimmingCharacters(in: .whitespaces)
        return pakete.count > 1 ? "\(sauber) \(index + 1)" : sauber
    }

    private func beschreibung(_ paket: WhatsAppPaket) -> String {
        let groesse = ByteCountFormatter.string(fromByteCount: Int64(paket.groesse), countStyle: .file)
        return "\(paket.sticker.count) Sticker, \(paket.animiert ? "bewegt" : "fest"), \(groesse)"
    }

    private func vorbereiten() async {
        guard !fertig else { return }
        var fest: [Umgewandelt] = [], bewegt: [Umgewandelt] = []
        for eintrag in sticker {
            if Task.isCancelled { return }
            do {
                let ergebnis = try await Umgewandelt.erzeuge(aus: bibliothek.original(eintrag))
                if ergebnis.sticker.animiert { bewegt.append(ergebnis) } else { fest.append(ergebnis) }
            } catch {
                fehlgeschlagen += 1
            }
            erledigt += 1
        }
        aufgefuellt = [fest, bewegt].contains { !$0.isEmpty && $0.count < Paketplaner.kleinstes }
        pakete = [fest, bewegt].flatMap { gruppe in
            Paketplaner.verteile(gruppe).map { teil in
                WhatsAppPaket(name: name, animiert: teil[0].sticker.animiert,
                              sticker: teil.map(\.sticker), symbol: teil[0].symbol)
            }
        }
        fertig = true
    }

    private func uebergib(_ index: Int) async {
        guard WhatsApp.istInstalliert else {
            problem = "WhatsApp ist auf diesem iPhone nicht installiert."
            return
        }
        var paket = pakete[index]
        paket.name = paketname(index)
        do {
            if try await WhatsApp.uebergib(paket) {
                uebergeben.insert(paket.id)
            } else {
                problem = "WhatsApp ließ sich nicht öffnen."
            }
        } catch {
            problem = error.localizedDescription
        }
    }
}

private struct Umgewandelt: Sendable {
    let sticker: WhatsAppSticker
    let symbol: Data

    static func erzeuge(aus original: Data) async throws -> Umgewandelt {
        try await Task.detached(priority: .userInitiated) {
            let sticker = try await WhatsAppSticker.erzeuge(aus: original)
            let folge = try await Bildfolge.lade(original, maxBilder: 1)
            guard let symbol = folge.quadrat(kante: 96) else { throw StickerFehler.unlesbar }
            return Umgewandelt(sticker: sticker, symbol: symbol)
        }.value
    }
}

/// Wandelt in GIF oder PNG um und öffnet den Teilen-Dialog von iOS.
struct TeilenView: View {
    let sticker: [Sticker]

    @Environment(Bibliothek.self) private var bibliothek
    @Environment(\.dismiss) private var schliessen
    @State private var dateien: [URL]?

    var body: some View {
        Group {
            if let dateien {
                if dateien.isEmpty {
                    ContentUnavailableView("Nicht umwandelbar", systemImage: "exclamationmark.triangle",
                                           description: Text("Keiner der Sticker ließ sich lesen."))
                } else {
                    TeilenDialog(dateien: dateien) { schliessen() }.ignoresSafeArea()
                }
            } else {
                ProgressView("Bereite Sticker vor")
            }
        }
        .presentationDetents([.medium, .large])
        .task { await vorbereiten() }
        .onDisappear {
            for datei in dateien ?? [] { try? FileManager.default.removeItem(at: datei) }
        }
    }

    private func vorbereiten() async {
        guard dateien == nil else { return }
        var fertig: [URL] = []
        for (nummer, eintrag) in sticker.enumerated() {
            guard let original = try? bibliothek.original(eintrag) else { continue }
            let datei = try? await Task.detached(priority: .userInitiated) { () async throws -> URL? in
                let folge = try await Bildfolge.lade(original)
                let bewegt = folge.anzahl > 1
                guard let inhalt = bewegt ? folge.gif() : folge.png() else { return nil }
                let ziel = FileManager.default.temporaryDirectory
                    .appending(path: "Sticker-\(nummer + 1).\(bewegt ? "gif" : "png")")
                try inhalt.write(to: ziel, options: .atomic)
                return ziel
            }.value
            if let datei { fertig.append(datei) }
        }
        dateien = fertig
    }
}

private struct TeilenDialog: UIViewControllerRepresentable {
    let dateien: [URL]
    let fertig: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let dialog = UIActivityViewController(activityItems: dateien, applicationActivities: nil)
        dialog.completionWithItemsHandler = { _, _, _, _ in fertig() }
        return dialog
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
