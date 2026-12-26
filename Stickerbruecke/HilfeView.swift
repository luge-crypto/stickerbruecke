import SwiftUI

struct HilfeView: View {
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        NavigationStack {
            List {
                Section {
                    schritt(1, "Schick in der TikTok-App deine Favoriten in einen Chat, "
                        + "am besten an ein eigenes Zweitkonto.")
                    schritt(2, "Öffne hier den Reiter „TikTok“, melde dich an und öffne diesen Chat.")
                    schritt(3, "Tippe auf „Chat durchsuchen“. Die App scrollt nach oben und sammelt alle Sticker.")
                    schritt(4, "Importiere die Auswahl, markiere sie unter „Sticker“ und tippe auf „Zu WhatsApp“.")
                } header: {
                    Text("Favoriten nach WhatsApp")
                } footer: {
                    Text("Der Umweg über den Chat ist nötig, weil TikTok die Favoriten nur in der eigenen App zeigt.")
                }
                Section("Wenn etwas nicht klappt") {
                    hilfe("Anmeldung mit Google oder Apple geht nicht",
                          "Beide sperren Anmeldungen in fremden Apps. Melde dich mit Telefonnummer oder "
                            + "E-Mail an. Ein Passwort legst du in der TikTok-App unter Konto fest.")
                    hilfe("Es werden keine Sticker gefunden",
                          "Tippe auf das Handsymbol und dann im Chat auf jeden Sticker, den du haben willst.")
                    hilfe("Import meldet „nicht lesbar“",
                          "Die Bildadressen laufen ab. Lade die Nachrichten neu und durchsuche den Chat noch einmal.")
                    hilfe("WhatsApp zeigt das Paket nicht",
                          "Tippe in der App noch einmal auf „Öffnen“. Die Übergabe gilt nur 60 Sekunden.")
                }
            }
            .navigationTitle("Anleitung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { schliessen() } }
            }
        }
    }

    private func schritt(_ nummer: Int, _ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Text("\(nummer)").font(.headline).foregroundStyle(Color.accentColor)
        }
    }

    private func hilfe(_ titel: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titel).font(.subheadline.weight(.semibold))
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
