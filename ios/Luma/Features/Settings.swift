import SwiftUI
import LumaCore

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var goalText: [NutrientKey: String] = [:]
    @State private var exportURL: URL?
    @State private var confirmWipe = false
    @State private var message: String?

    private let goalKeys: [NutrientKey] = [.energyKcal, .proteinG, .carbsG, .fatG, .fiberG, .magnesiumMg, .ironMg, .calciumMg]

    var body: some View {
        let profile = app.store.profile()
        Form {
            Section("Modus") {
                LabeledContent("Analyse", value: app.mode == .demo ? "Demo (lokal, Beispieldaten)" : "Live")
                if app.mode == .live {
                    SecureField("Beta-Zugangscode", text: $token)
                    Button("Zugangscode sichern") { Keychain.save(token, for: Keychain.betaToken); token = ""; message = "Gespeichert im Schlüsselbund." }
                        .disabled(token.isEmpty)
                }
            }
            Section("Fokus") {
                FlowChips(options: [.proteinG, .fiberG, .magnesiumMg, .ironMg, .calciumMg, .vitaminCMg, .vitaminDUg],
                          selection: Binding(get: { Set(profile.focus) }, set: { profile.focusRaw = NutrientKey.allCases.filter($0.contains).map(\.rawValue); save() }))
                Toggle("Kalorien ausblenden", isOn: Binding(get: { profile.hideEnergy }, set: { profile.hideEnergy = $0; save() }))
            }
            Section {
                ForEach(goalKeys) { key in
                    HStack {
                        Text(key.title)
                        Spacer()
                        TextField(key.unit.symbol, text: Binding(get: { goalText[key] ?? "" }, set: { goalText[key] = $0 }))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
                    }
                }
                Button("Ziele ab heute übernehmen") {
                    var targets: [NutrientKey: Decimal] = [:]
                    for (key, text) in goalText { if let value = LumaFormat.parseDecimal(text), value > 0 { targets[key] = value } }
                    try? app.store.setGoals(targets, from: app.today)
                    app.changed()
                    message = "Ziele gelten ab heute. Frühere Tage behalten ihre Ziele."
                }
            } header: { Text("Tagesziele") } footer: { Text("Richtwerte, keine medizinische Empfehlung.") }
            Section("Datenschutz") {
                Toggle("Text-Analyse erlaubt", isOn: Binding(get: { profile.textConsent }, set: { profile.textConsent = $0; save() }))
                    .disabled(!profile.textConsent)
                Toggle("Foto-Analyse erlaubt", isOn: Binding(get: { profile.photoConsent }, set: { profile.photoConsent = $0; save() }))
                    .disabled(!profile.photoConsent)
                Text("Erteilt wird die Einwilligung vor der ersten Analyse, hier kannst du sie widerrufen.").font(.footnote).foregroundStyle(Theme.inkSecondary)
                Toggle("Fotos auf dem Gerät behalten", isOn: Binding(get: { profile.keepPhotos }, set: { profile.keepPhotos = $0; save() }))
                Text("Ohne Einwilligung sendet Luma nichts. Audio wird nie übertragen.").font(.footnote).foregroundStyle(Theme.inkSecondary)
            }
            Section("Daten") {
                Button("Export erstellen (JSON)") { exportURL = try? app.store.export(timeZone: app.timeZone) }
                if let exportURL { ShareLink("Export teilen", item: exportURL) }
                Button("Alle Daten löschen", role: .destructive) { confirmWipe = true }
            }
            Section("Quellen & Lizenzen") {
                LabeledContent("Lebensmitteldaten", value: app.catalog.isDemo ? "Demo · Beispieldaten" : "\(app.catalog.bundled.source) \(app.catalog.bundled.version)")
                Text(app.catalog.bundled.license).font(.footnote)
                Text("Barcode-Daten: Open Food Facts (ODbL), sofern aktiviert.").font(.footnote)
            }
            if let message { Section { Text(message).font(.footnote) } }
        }
        .navigationTitle("Einstellungen")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        .onAppear {
            let goal = GoalVersion.active(on: app.today, in: app.store.goals())
            for key in goalKeys { if let value = goal?.target(key) { goalText[key] = LumaFormat.number(value, maxFractionDigits: 1) } }
        }
        .confirmationDialog("Alle Daten löschen?", isPresented: $confirmWipe, titleVisibility: .visible) {
            Button("Endgültig löschen", role: .destructive) {
                try? app.store.deleteAll()
                app.reloadCustomFoods()
                app.changed()
                dismiss()
            }
        } message: { Text("Mahlzeiten, Gerichte, Ziele, Fotos und Zugangscode werden von diesem Gerät entfernt.") }
    }

    private func save() { try? app.store.context.save(); app.changed() }
}
