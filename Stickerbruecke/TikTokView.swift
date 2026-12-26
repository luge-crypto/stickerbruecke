import SwiftUI
import WebKit

struct TikTokView: View {
    let sammler: TikTokSammler
    let zurBibliothek: () -> Void

    @State private var zeigtFunde = false
    @State private var zeigtHilfe = false
    @State private var fragtAbmelden = false

    var body: some View {
        NavigationStack {
            WebAnsicht(webView: sammler.webView)
                .ignoresSafeArea(.keyboard)
                .overlay(alignment: .top) {
                    if sammler.laedt { ProgressView().padding(10).background(.regularMaterial, in: .circle) }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { leiste }
                .navigationTitle("TikTok")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Anleitung", systemImage: "questionmark.circle") { zeigtHilfe = true }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Mehr", systemImage: "ellipsis.circle") {
                            Button("Nachrichten neu laden", systemImage: "arrow.clockwise") {
                                sammler.oeffneNachrichten(neu: true)
                            }
                            Button("Auswahl leeren", systemImage: "eraser") { sammler.leeren() }
                            Button("Von TikTok abmelden", systemImage: "rectangle.portrait.and.arrow.right",
                                   role: .destructive) { fragtAbmelden = true }
                        }
                    }
                }
        }
        .onAppear { sammler.oeffneNachrichten() }
        .sheet(isPresented: $zeigtFunde) {
            FundeView(sammler: sammler, fertig: zurBibliothek)
        }
        .sheet(isPresented: $zeigtHilfe) { HilfeView() }
        .confirmationDialog("Von TikTok abmelden?", isPresented: $fragtAbmelden, titleVisibility: .visible) {
            Button("Abmelden", role: .destructive) { Task { await sammler.abmelden() } }
        } message: {
            Text("Importierte Sticker bleiben erhalten.")
        }
    }

    private var leiste: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let meldung = sammler.meldung {
                Text(meldung).font(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button {
                    sammler.sucht ? sammler.sucheStoppen() : sammler.sucheStarten()
                } label: {
                    Label(sammler.sucht ? "Stopp" : "Chat durchsuchen",
                          systemImage: sammler.sucht ? "stop.fill" : "magnifyingglass")
                }
                .buttonStyle(.bordered)

                Button("Antippen", systemImage: "hand.tap") { sammler.antippenUmschalten() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .tint(sammler.antippen ? Color.accentColor : Color.secondary)
                    .accessibilityValue(sammler.antippen ? "an" : "aus")

                Spacer(minLength: 0)

                Button("\(sammler.funde.count) ansehen") { zeigtFunde = true }
                    .buttonStyle(.borderedProminent)
                    .monospacedDigit()
                    .disabled(sammler.funde.isEmpty)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }
}

private struct WebAnsicht: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Zeigt, was im Chat gefunden wurde, und importiert die Auswahl.
struct FundeView: View {
    let sammler: TikTokSammler
    let fertig: () -> Void

    @Environment(Bibliothek.self) private var bibliothek
    @Environment(\.dismiss) private var schliessen
    @State private var abgewaehlt: Set<String> = []
    @State private var erledigt: Int?

    private var auswahl: [Fund] { sammler.funde.filter { !abgewaehlt.contains($0.id) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 10)], spacing: 10) {
                    ForEach(sammler.funde) { fund in
                        let gewaehlt = !abgewaehlt.contains(fund.id)
                        Button {
                            if gewaehlt { abgewaehlt.insert(fund.id) } else { abgewaehlt.remove(fund.id) }
                        } label: {
                            Kachel(gewaehlt: gewaehlt) { FundBild(fund: fund) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Gefundener Sticker")
                        .accessibilityAddTraits(gewaehlt ? .isSelected : [])
                    }
                }
                .padding()
            }
            .disabled(erledigt != nil)
            .navigationTitle("Gefunden")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { schliessen() }.disabled(erledigt != nil)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(abgewaehlt.isEmpty ? "Keine" : "Alle") {
                        abgewaehlt = abgewaehlt.isEmpty ? Set(sammler.funde.map(\.id)) : []
                    }
                    .disabled(erledigt != nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Group {
                    if let erledigt {
                        ProgressView(value: Double(erledigt), total: Double(max(1, auswahl.count))) {
                            Text("Importiere \(erledigt) von \(auswahl.count)").monospacedDigit()
                        }
                    } else {
                        Button {
                            Task { await importieren() }
                        } label: {
                            Text("\(auswahl.count) importieren").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(auswahl.isEmpty)
                    }
                }
                .padding()
                .background(.bar)
            }
        }
        .interactiveDismissDisabled(erledigt != nil)
    }

    private func importieren() async {
        let liste = auswahl
        var neu = 0, doppelt = 0, fehler = 0
        erledigt = 0
        for fund in liste {
            if bibliothek.kennt(tiktokID: fund.id) {
                doppelt += 1
            } else if let daten = try? await TikTokSammler.lade(fund) {
                switch await bibliothek.fuegeHinzu(daten, tiktokID: fund.id) {
                case .neu: neu += 1
                case .doppelt: doppelt += 1
                case .unlesbar: fehler += 1
                }
            } else {
                fehler += 1
            }
            erledigt = (erledigt ?? 0) + 1
        }
        bibliothek.hinweis = Bibliothek.zusammenfassung(neu: neu, doppelt: doppelt, fehler: fehler)
        schliessen()
        fertig()
    }
}

private struct FundBild: View {
    let fund: Fund

    var body: some View {
        if let daten = fund.daten, let bild = UIImage(data: daten) {
            Image(uiImage: bild).resizable().scaledToFit()
        } else {
            AsyncImage(url: fund.url) { phase in
                switch phase {
                case .success(let bild): bild.resizable().scaledToFit()
                case .failure: Image(systemName: "photo").foregroundStyle(.secondary)
                default: ProgressView()
                }
            }
        }
    }
}
