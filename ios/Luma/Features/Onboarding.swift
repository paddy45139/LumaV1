import SwiftUI
import LumaCore

struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    @State private var page = 0
    @State private var focus: Set<NutrientKey> = [.proteinG, .magnesiumMg]
    @State private var hideEnergy = false
    @State private var kcal = ""
    @State private var protein = ""

    private let options: [NutrientKey] = [.proteinG, .fiberG, .magnesiumMg, .ironMg, .calciumMg, .vitaminCMg, .vitaminDUg]

    var body: some View {
        VStack {
            TabView(selection: $page) {
                welcome.tag(0)
                focusPage.tag(1)
                privacy.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            VStack(spacing: 10) {
                Button(page < 2 ? "Weiter" : "Los geht’s") { page < 2 ? withAnimation { page += 1 } : finish() }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("onboardingNext")
                if page < 2 { Button("Überspringen") { finish() }.accessibilityIdentifier("onboardingSkip") }
            }
            .padding()
        }
        .lumaBackground()
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text("Luma").font(.system(size: 48, weight: .semibold, design: .rounded)).foregroundStyle(Theme.forest)
            Text("Sag oder zeig, was du isst – Luma rechnet die Nährwerte aus echten Lebensmitteldaten.").font(.title2).foregroundStyle(Theme.ink)
            Text("Ohne Konto. Deine Daten bleiben auf deinem iPhone.").foregroundStyle(Theme.inkSecondary)
            if app.mode == .demo { DemoBadge() }
            Spacer()
        }
        .padding(28)
    }

    private var focusPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Worauf möchtest du achten?").font(.title2.weight(.semibold))
                FlowChips(options: options, selection: $focus)
                Toggle("Kalorien ausblenden", isOn: $hideEnergy)
                Text("Ziele (optional)").font(.headline)
                HStack { Text("Energie"); Spacer(); TextField("kcal", text: $kcal).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 100) }
                HStack { Text("Eiweiß"); Spacer(); TextField("g", text: $protein).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 100) }
                Text("Luma stellt keine Diagnosen und gibt keine medizinischen Empfehlungen.").font(.footnote).foregroundStyle(Theme.inkSecondary)
            }
            .padding(28)
        }
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(Theme.forest)
            Text("Deine Daten").font(.title2.weight(.semibold))
            Text("Mahlzeiten speichert Luma nur auf diesem Gerät. Für Sprache und Fotos fragt Luma vor der ersten Analyse getrennt um Erlaubnis, Text oder ein verkleinertes Foto an den Analyse-Dienst zu senden.")
            Text("Du kannst alles auch manuell eintragen und jederzeit exportieren oder löschen.").foregroundStyle(Theme.inkSecondary)
            Spacer()
        }
        .padding(28)
    }

    private func finish() {
        let profile = app.store.profile()
        profile.focusRaw = options.filter(focus.contains).map(\.rawValue)
        profile.hideEnergy = hideEnergy
        profile.onboardingDone = true
        var targets: [NutrientKey: Decimal] = [:]
        if let value = LumaFormat.parseDecimal(kcal), value > 0 { targets[.energyKcal] = value }
        if let value = LumaFormat.parseDecimal(protein), value > 0 { targets[.proteinG] = value }
        if !targets.isEmpty { try? app.store.setGoals(targets, from: app.today) }
        try? app.store.context.save()
        app.changed()
    }
}

struct FlowChips: View {
    let options: [NutrientKey]
    @Binding var selection: Set<NutrientKey>
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], alignment: .leading, spacing: 10) {
            ForEach(options) { key in
                let on = selection.contains(key)
                Button { if on { selection.remove(key) } else { selection.insert(key) } } label: {
                    Text(key.title).font(.subheadline.weight(.medium))
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(on ? Theme.pistachio : Theme.cardSecondary, in: Capsule())
                        .foregroundStyle(Theme.ink)
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
