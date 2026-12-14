import PhotosUI
import SwiftUI
import LumaCore

struct CaptureFlow: View {
    var start: CaptureRoute?
    @Environment(AppModel.self) private var app
    @State private var path = NavigationPath()
    @State private var text = ""

    private func finish() { app.isCapturing = false }

    var body: some View {
        NavigationStack(path: $path) {
            menu
                .navigationDestination(for: CaptureRoute.self) { route in
                    switch route {
                    case .speech: SpeechCaptureView(path: $path)
                    case .photo: PhotoCaptureView(path: $path)
                    case .barcode: BarcodeCaptureView(path: $path)
                    case .templates: TemplatesView(path: $path)
                    case .search, .text: EmptyView()
                    }
                }
                .navigationDestination(for: ReviewModel.self) { ReviewView(model: $0, onFinish: finish) }
        }
        .onAppear {
            guard path.isEmpty, let start else { return }
            if start == .search { path.append(ReviewModel(app: app, showAddFood: true)) } else { path.append(start) }
        }
    }

    private var menu: some View {
        ScrollView {
            VStack(spacing: 12) {
                if app.mode == .demo { DemoBadge().frame(maxWidth: .infinity, alignment: .leading) }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    tile("Sprechen", "mic.fill", Theme.pistachio) { path.append(CaptureRoute.speech) }
                    tile("Foto", "camera.fill", Theme.peach) { path.append(CaptureRoute.photo) }
                    tile("Barcode", "barcode.viewfinder", Theme.lilac) { path.append(CaptureRoute.barcode) }
                    tile("Suchen", "magnifyingglass", Theme.cardSecondary) { path.append(ReviewModel(app: app, showAddFood: true)) }
                }
                Button { path.append(CaptureRoute.templates) } label: {
                    Label("Gerichte & Zuletzt gegessen", systemImage: "clock.arrow.circlepath").frame(maxWidth: .infinity, alignment: .leading)
                }
                .card()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Oder schreib es auf").font(.headline)
                    TextField("z. B. „60 g Haferflocken und 150 g Joghurt“", text: $text, axis: .vertical)
                        .lineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("captureText")
                    Button("Weiter") {
                        let model = ReviewModel(app: app)
                        path.append(model)
                        model.analyze(.text(text))
                        text = ""
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(text.trimmingCharacters(in: .whitespaces).count < 2)
                    .accessibilityIdentifier("captureTextSend")
                }
                .card()
            }
            .padding()
        }
        .lumaBackground()
        .navigationTitle("Eintragen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { finish() } } }
    }

    private func tile(_ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: symbol).font(.title2).foregroundStyle(Theme.forest)
                Text(title).font(.headline).foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
            .padding()
            .background(color.opacity(0.55), in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
        .accessibilityIdentifier("capture-\(title)")
    }
}

struct SpeechPanel: View {
    @State var recorder = SpeechRecorder()
    @State private var text = ""
    var onDone: (String?) -> Void

    var body: some View {
        VStack(spacing: 20) {
            switch recorder.state {
            case .denied, .unavailable:
                Label(recorder.state == .denied ? "Mikrofon oder Spracherkennung nicht erlaubt. Du kannst die Freigabe in den iOS-Einstellungen ändern."
                      : "Diktat auf dem Gerät ist gerade nicht verfügbar.", systemImage: "mic.slash")
                    .foregroundStyle(Theme.inkSecondary)
                if recorder.state == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("iOS-Einstellungen öffnen", destination: url)
                }
                Text("Stattdessen tippen").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            case .recording:
                Circle().fill(Theme.pistachio)
                    .frame(width: 120 + CGFloat(recorder.level) * 60, height: 120 + CGFloat(recorder.level) * 60)
                    .overlay(Image(systemName: "mic.fill").font(.largeTitle).foregroundStyle(Theme.forest))
                    .animation(.easeOut(duration: 0.15), value: recorder.level)
                    .accessibilityLabel("Aufnahme läuft")
                Text("\(Int(recorder.elapsed)) / \(Int(SpeechRecorder.maxDuration)) s").font(.caption).monospacedDigit().foregroundStyle(Theme.inkSecondary)
            default:
                EmptyView()
            }
            TextField("Was hast du gegessen?", text: $text, axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.roundedBorder)
                .disabled(recorder.state == .recording)
            if recorder.state == .recording {
                Button("Fertig") { recorder.stop() }.buttonStyle(PrimaryButtonStyle())
            } else {
                Button("Weiter") { onDone(text) }.buttonStyle(PrimaryButtonStyle()).disabled(text.trimmingCharacters(in: .whitespaces).count < 2)
                if recorder.state != .denied && recorder.state != .unavailable {
                    Button("Erneut sprechen") { Task { await recorder.start() } }.buttonStyle(SecondaryButtonStyle())
                }
            }
            Text("Die Sprache wird auf dem iPhone erkannt; Audio wird nicht gespeichert.").font(.caption2).foregroundStyle(Theme.inkSecondary)
        }
        .padding()
        .onChange(of: recorder.transcript) { _, value in text = value }
        .task { await recorder.start() }
        .onDisappear { recorder.cancel() }
    }
}

struct SpeechCaptureView: View {
    @Binding var path: NavigationPath
    @Environment(AppModel.self) private var app
    var body: some View {
        SpeechPanel { text in
            guard let text else { return }
            let model = ReviewModel(app: app)
            path.append(model)
            model.analyze(.text(text))
        }
        .lumaBackground()
        .navigationTitle("Sprechen")
    }
}

struct SpeechSheet: View {
    var onDone: (String?) -> Void
    var body: some View {
        NavigationStack {
            SpeechPanel(onDone: onDone)
                .navigationTitle("Korrektur sprechen")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { onDone(nil) } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct PhotoCaptureView: View {
    @Binding var path: NavigationPath
    @Environment(AppModel.self) private var app
    @State private var showCamera = false
    @State private var pick: PhotosPickerItem?
    @State private var hint = ""
    @State private var error: String?

    var body: some View {
        VStack(spacing: 14) {
            if app.mode == .demo {
                Text("In der Demo wird nur das Beispielbild analysiert. Eigene Fotos werden nicht ausgewertet.").font(.footnote).foregroundStyle(Theme.inkSecondary)
                if let sample = app.sampleImage {
                    Button("Beispielbild verwenden") { analyze(sample) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("demoPhoto")
                }
            }
            Button { showCamera = true } label: { Label("Foto aufnehmen", systemImage: "camera") }.buttonStyle(SecondaryButtonStyle())
            PhotosPicker(selection: $pick, matching: .images) { Label("Aus Mediathek wählen", systemImage: "photo") }.buttonStyle(SecondaryButtonStyle())
            TextField("Hinweis (optional), z. B. „mit Tofu statt Lachs“", text: $hint).textFieldStyle(.roundedBorder)
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.warning) }
            Text("Fotos werden verkleinert (max. 1600 px), ohne Standort-Metadaten übertragen und nur gespeichert, wenn du es in den Einstellungen erlaubst.")
                .font(.caption2).foregroundStyle(Theme.inkSecondary)
            Spacer()
        }
        .padding()
        .lumaBackground()
        .navigationTitle("Foto")
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in showCamera = false; if let image { process(image) } }.ignoresSafeArea()
        }
        .onChange(of: pick) { _, item in
            Task {
                guard let item, let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                process(image)
            }
        }
    }

    private func process(_ image: UIImage) {
        guard let jpeg = ImagePreprocessor.prepare(image) else { error = "Das Foto konnte nicht vorbereitet werden."; return }
        analyze(jpeg)
    }

    private func analyze(_ jpeg: Data) {
        let model = ReviewModel(app: app)
        path.append(model)
        model.analyze(.photo(jpeg, hint.isEmpty ? nil : hint))
    }
}

struct BarcodeCaptureView: View {
    @Binding var path: NavigationPath
    @Environment(AppModel.self) private var app
    @State private var code = ""
    @State private var message: String?
    @State private var loading = false
    @State private var customPrefill: String?

    var body: some View {
        VStack(spacing: 14) {
            if BarcodeScanner.isAvailable {
                BarcodeScanner { lookup($0) }
                    .frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                    .accessibilityLabel("Barcode-Scanner")
            } else {
                Text("Scanner auf diesem Gerät nicht verfügbar. Gib den Code ein.").font(.footnote).foregroundStyle(Theme.inkSecondary)
            }
            HStack {
                TextField("Barcode eingeben", text: $code).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                Button("Suchen") { lookup(code) }.disabled(code.count < 8 || loading)
            }
            if loading { ProgressView() }
            if let message { Text(message).font(.footnote).foregroundStyle(Theme.warning) }
            Spacer()
        }
        .padding()
        .lumaBackground()
        .navigationTitle("Barcode")
        .sheet(item: Binding(get: { customPrefill.map { IdentifiedString(value: $0) } }, set: { customPrefill = $0?.value })) { prefill in
            NavigationStack {
                CustomFoodView(barcode: prefill.value) { food in
                    customPrefill = nil
                    openReview(food)
                }
            }
        }
    }

    private func lookup(_ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespaces)
        guard Barcode.isValid(value) else { message = "Dieser Barcode ist ungültig."; return }
        if let local = app.catalog.food(barcode: value) { openReview(local); return }
        loading = true
        message = nil
        Task {
            defer { loading = false }
            do {
                if let food = try await app.analysis.barcode(value) {
                    if (try? FoodValidator.validate(food)) != nil { openReview(food) }
                    else { message = "Nährwerte unvollständig. Bitte ergänze sie."; customPrefill = value }
                } else {
                    message = "Produkt nicht gefunden. Du kannst es selbst anlegen."
                    customPrefill = value
                }
            } catch let failure as AnalysisFailure {
                message = failure.message
                customPrefill = value
            } catch {
                message = "Suche fehlgeschlagen."
            }
        }
    }

    private func openReview(_ food: FoodVersion) {
        let item = DraftItem(query: food.name, quantity: nil, unit: QuantityUnit(rawValue: food.basisUnit.rawValue), preparation: food.preparation, origin: .manual, food: food)
        path.append(ReviewModel(app: app, draft: MealDraft(title: food.name, items: [item])))
    }
}

struct IdentifiedString: Identifiable { let value: String; var id: String { value } }

struct TemplatesView: View {
    @Binding var path: NavigationPath
    @Environment(AppModel.self) private var app
    @State private var portions: [UUID: Int] = [:]

    var body: some View {
        let _ = app.dataVersion
        List {
            Section("Gerichte") {
                let templates = app.store.templates()
                if templates.isEmpty { Text("Noch keine Gerichte. Speichere eine Mahlzeit „Als Gericht merken“.").foregroundStyle(Theme.inkSecondary) }
                ForEach(templates) { template in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            if template.favorite { Image(systemName: "star.fill").foregroundStyle(Theme.warning) }
                            Text(template.title).font(.headline)
                            Spacer()
                            Text("v\(template.version)").font(.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Stepper("\(portions[template.id] ?? 1) von \(Int(template.servings)) Portion(en)",
                                value: Binding(get: { portions[template.id] ?? 1 }, set: { portions[template.id] = $0 }), in: 1...max(1, Int(template.servings) * 2))
                        Button("Eintragen") {
                            path.append(ReviewModel(app: app, draft: app.store.templateDraft(template, portions: Decimal(portions[template.id] ?? 1))))
                        }
                    }
                    .swipeActions { Button("Löschen", role: .destructive) { try? app.store.deleteTemplate(template); app.changed() } }
                }
            }
            Section("Zuletzt gegessen") {
                ForEach(app.store.recentMeals()) { meal in
                    Button {
                        let items = meal.sortedItems.map { record -> DraftItem in var item = record.draftItem; item.id = UUID().uuidString; return item }
                        path.append(ReviewModel(app: app, draft: MealDraft(title: meal.title, items: items)))
                    } label: {
                        HStack {
                            Text(meal.title)
                            Spacer()
                            Text(LumaFormat.total(meal.energy, key: .energyKcal)).foregroundStyle(Theme.inkSecondary)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .lumaBackground()
        .navigationTitle("Gerichte")
    }
}
