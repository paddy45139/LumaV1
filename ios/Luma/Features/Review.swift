import SwiftUI
import LumaCore

enum ConsentKind: String, Identifiable { case text, photo; var id: String { rawValue } }

@Observable @MainActor
final class ReviewModel: Hashable, Identifiable {
    enum Phase: Equatable { case idle, analyzing(String), failed(AnalysisFailure) }
    enum Input: Equatable {
        case text(String), photo(Data, String?)
        var isPhoto: Bool { if case .photo = self { return true } else { return false } }
    }

    nonisolated static func == (lhs: ReviewModel, rhs: ReviewModel) -> Bool { lhs === rhs }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    let app: AppModel
    let editing: MealRecord?
    var draft: MealDraft
    var mealType: MealType
    var date: Date
    var phase: Phase = .idle
    var highlighted: Set<String> = []
    var removedNames: [String] = []
    var pendingConsent: ConsentKind?
    var saveAsTemplate = false
    var templateServings: Decimal = 1
    var photo: Data?
    var showAddFood = false
    var replacingItemId: String?
    var saved = false
    var saveError: String?
    private var pendingInput: Input?
    private var lastInput: Input?
    private var task: Task<Void, Never>?

    init(app: AppModel, draft: MealDraft = MealDraft(), editing: MealRecord? = nil, showAddFood: Bool = false) {
        self.app = app
        self.draft = draft
        self.editing = editing
        self.showAddFood = showAddFood
        let date = editing?.occurredAt ?? Self.defaultDate(app)
        self.date = date
        mealType = editing?.type ?? MealType.suggested(for: date)
    }

    private static func defaultDate(_ app: AppModel) -> Date {
        if app.selectedDay == app.today { return app.now }
        return app.selectedDay.start(in: app.timeZone).addingTimeInterval(12 * 3600)
    }

    var day: LocalDay { LocalDay(date: date, timeZone: app.timeZone) }
    var isAnalyzing: Bool { if case .analyzing = phase { return true } else { return false } }
    var canSave: Bool { !draft.items.isEmpty && draft.blockingIssues.isEmpty && !isAnalyzing }

    func analyze(_ input: Input) {
        let profile = app.store.profile()
        let granted = input.isPhoto ? profile.photoConsent : profile.textConsent
        guard granted else {
            pendingInput = input
            pendingConsent = input.isPhoto ? .photo : .text
            return
        }
        run(input)
    }

    func grantConsent(_ kind: ConsentKind) {
        let profile = app.store.profile()
        if kind == .photo { profile.photoConsent = true } else { profile.textConsent = true }
        profile.consentVersion = 1
        profile.consentAt = Date()
        try? app.store.context.save()
        pendingConsent = nil
        if let input = pendingInput { pendingInput = nil; run(input) }
    }

    func declineConsent() {
        pendingConsent = nil
        pendingInput = nil
        if draft.items.isEmpty { showAddFood = true }
    }

    private func run(_ input: Input) {
        guard let ticket = try? draft.beginAnalysis() else { return }
        lastInput = input
        if case .photo(let data, _) = input { photo = data }
        phase = .analyzing(input.isPhoto ? "Foto wird analysiert …" : "Wird verstanden …")
        let items = draft.analysisItems
        let client = app.analysis
        task = Task {
            do {
                let result: AnalysisResult
                switch input {
                case .text(let text):
                    result = try await client.parse(requestId: ticket.requestId, revision: ticket.revision, text: text, items: items)
                case .photo(let data, let hint):
                    result = try await client.photo(requestId: ticket.requestId, revision: ticket.revision, jpeg: data, hint: hint)
                }
                guard !Task.isCancelled else { return }
                self.apply(result, photo: input.isPhoto)
            } catch is CancellationError {
            } catch let failure as AnalysisFailure {
                if !Task.isCancelled { self.fail(failure) }
            } catch {
                if !Task.isCancelled { self.fail(.offline) }
            }
        }
    }

    private func apply(_ result: AnalysisResult, photo: Bool) {
        do {
            let change = try draft.apply(result, matcher: app.catalog.matcher, imageEstimate: photo)
            if photo { draft.photoUploaded = true }
            highlighted = change.changedIds.union(change.addedIds)
            removedNames = change.removed.map(\.displayName)
            phase = .idle
            Task { try? await Task.sleep(for: .seconds(2.5)); self.highlighted = [] }
        } catch DraftError.staleResponse {
            // Older response after a newer edit: ignored by design.
        } catch {
            fail(.invalidResponse)
        }
    }

    private func fail(_ failure: AnalysisFailure) {
        draft.cancelAnalysis()
        phase = .failed(failure)
    }

    func cancelAnalysis() {
        task?.cancel()
        draft.cancelAnalysis()
        phase = .idle
    }

    /// Only on explicit user action (no automatic paid retry).
    func retry() { if let lastInput { run(lastInput) } }

    func continueManually() { phase = .idle; showAddFood = draft.items.isEmpty }

    func setQuantity(_ id: String, _ quantity: Decimal?, unit: QuantityUnit?) {
        draft.edit(id) { item in
            item.quantity = quantity
            if let unit { item.unit = unit }
            item.origin = .manual
        }
    }

    func setPreparation(_ id: String, _ preparation: Preparation) {
        draft.edit(id) { item in
            item.preparation = preparation
            item.food = nil
            MealDraft.resolve(&item, matcher: self.app.catalog.matcher)
        }
    }

    func choose(_ food: FoodVersion, for id: String) {
        draft.edit(id) { item in
            item.food = food
            item.query = food.name
            item.preparation = food.preparation
            item.needsReview = false
            if item.unit == nil { item.unit = QuantityUnit(rawValue: food.basisUnit.rawValue) }
        }
    }

    func add(_ item: DraftItem) {
        if let replacingItemId, let food = item.food {
            choose(food, for: replacingItemId)
            setQuantity(replacingItemId, item.quantity, unit: item.unit)
            self.replacingItemId = nil
        } else {
            draft.add(item)
            highlighted = [item.id]
        }
    }

    func remove(_ id: String) { draft.remove(id) }
    func undo() { draft.undo() }

    func save() -> Bool {
        do {
            if let editing {
                let keptDay = date == editing.occurredAt ? LocalDay(editing.localDay) : nil
                try app.store.update(editing, with: draft, type: mealType, at: date, day: keptDay ?? day)
            } else {
                try app.store.save(&draft, type: mealType, at: date, day: day, timeZone: app.timeZone, photo: photo, keepPhoto: app.store.profile().keepPhotos)
            }
            if saveAsTemplate {
                try app.store.saveTemplate(title: draft.title.isEmpty ? "Gericht" : draft.title, servings: templateServings, favorite: true, items: draft.items)
            }
            draft.items.compactMap(\.food).forEach(app.catalog.recordUse)
            app.selectedDay = day
            app.changed()
            saved = true
            return true
        } catch {
            saveError = (error as? LocalizedError)?.errorDescription ?? "Speichern fehlgeschlagen. Es wurde nichts verändert."
            return false
        }
    }
}

struct ReviewView: View {
    @Bindable var model: ReviewModel
    var onFinish: () -> Void
    @Environment(AppModel.self) private var app
    @State private var correction = ""
    @State private var confirmDiscard = false
    @State private var showSpeech = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if app.mode == .demo { DemoBadge() }
                header
                if let photo = model.photo, let image = UIImage(data: photo) {
                    Image(uiImage: image).resizable().scaledToFill().frame(height: 160).clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                        .accessibilityLabel("Foto der Mahlzeit")
                }
                if let question = model.draft.question { questionBubble(question) }
                statusBanner
                itemsCard
                if !model.draft.items.isEmpty { TotalsCard(snapshots: model.draft.snapshots, focus: app.store.profile().focus) }
                templateToggle
            }
            .padding()
            .padding(.bottom, 90)
        }
        .lumaBackground()
        .navigationTitle(model.editing == nil ? "Prüfen" : "Bearbeiten")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Abbrechen") { model.draft.items.isEmpty || model.saved ? onFinish() : (confirmDiscard = true) }
            }
            ToolbarItem(placement: .primaryAction) {
                Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!model.draft.canUndo).accessibilityLabel("Rückgängig")
            }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .confirmationDialog("Änderungen verwerfen?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Verwerfen", role: .destructive) { model.cancelAnalysis(); onFinish() }
            Button("Weiter bearbeiten", role: .cancel) {}
        }
        .sheet(item: $model.pendingConsent) { kind in
            ConsentView(kind: kind, onAccept: { model.grantConsent(kind) }, onDecline: { model.declineConsent() })
                .presentationDetents([.large])
        }
        .sheet(isPresented: $model.showAddFood) {
            NavigationStack { FoodSearchView { item in model.add(item); model.showAddFood = false } }
        }
        .sheet(isPresented: $showSpeech) {
            SpeechSheet { text in showSpeech = false; if let text { model.analyze(.text(text)) } }
        }
        .alert("Nicht gespeichert", isPresented: Binding(get: { model.saveError != nil }, set: { if !$0 { model.saveError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.saveError ?? "") }
        .sensoryFeedback(.success, trigger: model.saved)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Titel", text: $model.draft.title)
                .font(.title2.weight(.semibold))
                .accessibilityIdentifier("mealTitle")
            HStack {
                Picker("Mahlzeit", selection: $model.mealType) {
                    ForEach(MealType.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                Spacer()
                DatePicker("Zeit", selection: $model.date, in: ...Date().addingTimeInterval(3600), displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
            }
        }
        .card()
    }

    private func questionBubble(_ question: String) -> some View {
        Label(question, systemImage: "questionmark.bubble")
            .font(.subheadline)
            .foregroundStyle(Theme.ink)
            .card()
            .background(Theme.lilac.opacity(0.35), in: RoundedRectangle(cornerRadius: Theme.radius))
    }

    @ViewBuilder private var statusBanner: some View {
        switch model.phase {
        case .analyzing(let text):
            HStack {
                ProgressView()
                Text(text).font(.subheadline)
                Spacer()
                Button("Abbrechen") { model.cancelAnalysis() }.font(.subheadline.weight(.semibold))
            }
            .card()
        case .failed(let failure):
            VStack(alignment: .leading, spacing: 10) {
                Label(failure.message, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning)
                HStack {
                    if failure.retryable { Button("Erneut versuchen") { model.retry() }.buttonStyle(SecondaryButtonStyle()) }
                    Button("Manuell weiter") { model.continueManually() }.buttonStyle(SecondaryButtonStyle())
                }
            }
            .card()
        case .idle:
            if !model.removedNames.isEmpty {
                Text("Entfernt: \(model.removedNames.joined(separator: ", "))").font(.footnote).foregroundStyle(Theme.inkSecondary)
            }
        }
    }

    private var itemsCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Zutaten").font(.headline)
            if model.draft.items.isEmpty && !model.isAnalyzing {
                EmptyStateView(symbol: "fork.knife", title: "Noch keine Zutaten", message: "Füge ein Lebensmittel hinzu oder beschreibe dein Essen.")
            }
            ForEach(model.draft.items) { item in
                DraftItemRow(item: item, highlighted: model.highlighted.contains(item.id), model: model)
                Divider()
            }
            Button { model.replacingItemId = nil; model.showAddFood = true } label: {
                Label("Lebensmittel hinzufügen", systemImage: "plus.circle")
            }
            .padding(.top, 6)
            .accessibilityIdentifier("addFood")
        }
        .card()
    }

    private var templateToggle: some View {
        VStack(alignment: .leading) {
            Toggle("Als Gericht merken", isOn: $model.saveAsTemplate)
            if model.saveAsTemplate {
                Stepper("Ergibt \(LumaFormat.number(model.templateServings, maxFractionDigits: 0)) Portion(en)",
                        value: Binding(get: { NSDecimalNumber(decimal: model.templateServings).intValue },
                                       set: { model.templateServings = Decimal($0) }), in: 1...12)
            }
        }
        .card()
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            if let issue = model.draft.blockingIssues.first, !model.draft.items.isEmpty {
                Text(issue).font(.footnote).foregroundStyle(Theme.warning).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                TextField("Korrigieren, z. B. „nur 40 g Haferflocken“", text: $correction)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.send)
                    .onSubmit(sendCorrection)
                    .disabled(model.isAnalyzing)
                Button { showSpeech = true } label: { Image(systemName: "mic.fill") }
                    .accessibilityLabel("Korrektur sprechen")
                    .disabled(model.isAnalyzing)
            }
            Button("Speichern") {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                Task { @MainActor in
                    await Task.yield()
                    if model.save() { onFinish() }
                }
            }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!model.canSave)
                .accessibilityIdentifier("saveMeal")
        }
        .padding()
        .background(.bar)
    }

    private func sendCorrection() {
        let text = correction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        correction = ""
        model.analyze(.text(text))
    }
}

struct DraftItemRow: View {
    let item: DraftItem
    let highlighted: Bool
    let model: ReviewModel
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                FoodGlyph(category: item.food?.category)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayName).font(.body.weight(.medium))
                    Text(subtitle).font(.caption).foregroundStyle(Theme.inkSecondary)
                }
                Spacer()
                if item.isEstimated { EstimatedBadge() }
                Button(role: .destructive) { model.remove(item.id) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkSecondary) }
                    .accessibilityLabel("\(item.displayName) entfernen")
            }
            HStack {
                TextField("Menge", text: $text)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .frame(width: 80)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(commit)
                    .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
                    .accessibilityLabel("Menge für \(item.displayName)")
                Menu(item.unit?.label ?? "Einheit") {
                    ForEach(units, id: \.self) { unit in Button(unit.label) { model.setQuantity(item.id, item.quantity, unit: unit) } }
                }
                Spacer()
                if let kcal = item.snapshot?.contribution(.energyKcal) {
                    Text(LumaFormat.amount(kcal, key: .energyKcal)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.inkSecondary)
                }
            }
            if let issue = item.issue { issueView(issue) }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .background(highlighted ? Theme.pistachio.opacity(0.45) : .clear, in: RoundedRectangle(cornerRadius: 12))
        .animation(.easeInOut(duration: 0.4), value: highlighted)
        .onAppear { text = item.quantity.map { LumaFormat.number($0, maxFractionDigits: 2) } ?? "" }
        .onChange(of: item.quantity) { _, value in if !focused { text = value.map { LumaFormat.number($0, maxFractionDigits: 2) } ?? "" } }
    }

    private var subtitle: String {
        var parts: [String] = []
        if item.preparation != .unknown { parts.append(item.preparation.label) }
        if let food = item.food { parts.append(food.source == "demo" ? "Demo · Beispieldaten" : food.attribution) }
        return parts.joined(separator: " · ")
    }

    private var units: [QuantityUnit] {
        guard let food = item.food else { return [.g, .ml, .piece] }
        return [QuantityUnit(rawValue: food.basisUnit.rawValue) ?? .g] + food.portions.map(\.unit).filter { $0.rawValue != food.basisUnit.rawValue }
    }

    private func commit() {
        let value = LumaFormat.parseDecimal(text)
        if value != item.quantity { model.setQuantity(item.id, value.flatMap { $0 > 0 ? $0 : nil }, unit: item.unit ?? item.food.flatMap { QuantityUnit(rawValue: $0.basisUnit.rawValue) }) }
    }

    @ViewBuilder private func issueView(_ issue: DraftIssue) -> some View {
        HStack {
            Label(issue.message, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(Theme.warning)
            Spacer()
            switch issue {
            case .ambiguous:
                Menu("Wählen") {
                    ForEach(item.alternatives) { food in Button("\(food.name) (\(food.preparation.label))") { model.choose(food, for: item.id) } }
                    ForEach([Preparation.raw, .cooked, .dry], id: \.self) { prep in Button("Zustand: \(prep.label)") { model.setPreparation(item.id, prep) } }
                }.font(.caption.weight(.semibold))
            case .noMatch, .missingRequiredNutrients:
                Button("Lebensmittel wählen") { model.replacingItemId = item.id; model.showAddFood = true }.font(.caption.weight(.semibold))
            default:
                EmptyView()
            }
        }
    }
}

struct TotalsCard: View {
    let snapshots: [NutrientSnapshot]
    let focus: [NutrientKey]

    var body: some View {
        let totals = NutritionCalculator.totals(snapshots)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Summe").font(.headline)
                Spacer()
                if let energy = totals[.energyKcal] { Text(LumaFormat.total(energy, key: .energyKcal)).font(.headline).monospacedDigit() }
            }
            ForEach(Array(([NutrientKey.proteinG, .carbsG, .fatG] + focus.filter { ![.energyKcal, .proteinG, .carbsG, .fatG].contains($0) }).enumerated()), id: \.element) { index, key in
                HStack {
                    Circle().fill(Theme.accent(index)).frame(width: 10, height: 10)
                    Text(key.title)
                    Spacer()
                    Text(totals[key].map { LumaFormat.total($0, key: key) } ?? "Keine Angabe").monospacedDigit().foregroundStyle(Theme.inkSecondary)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
            }
            Text("Berechnet aus Lebensmitteldaten, nicht von der KI.").font(.caption2).foregroundStyle(Theme.inkSecondary)
        }
        .card()
    }
}

struct ConsentView: View {
    let kind: ConsentKind
    var onAccept: () -> Void
    var onDecline: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: kind == .photo ? "camera.viewfinder" : "text.bubble").font(.largeTitle).foregroundStyle(Theme.forest)
            Text(kind == .photo ? "Foto analysieren lassen?" : "Text analysieren lassen?").font(.title2.weight(.semibold))
            Text(kind == .photo
                 ? "Für die Erkennung wird ein verkleinertes Foto ohne Standortdaten an den Luma-Server und von dort an OpenAI übertragen. Das Foto wird dort nicht dauerhaft gespeichert."
                 : "Für die Erkennung wird dein Text (nicht die Audioaufnahme) an den Luma-Server und von dort an OpenAI übertragen. Er wird dort nicht dauerhaft gespeichert.")
            Text("Die Nährwerte berechnet Luma selbst aus Lebensmitteldaten. Du kannst die Einwilligung jederzeit in den Einstellungen widerrufen und Luma auch ohne Analyse manuell nutzen.")
                .foregroundStyle(Theme.inkSecondary)
            if app.mode == .demo { Text("Demo-Modus: Es werden keine Daten übertragen.").font(.footnote.weight(.semibold)) }
            Spacer()
            Button("Einverstanden") { onAccept() }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("consentAccept")
            Button("Nein, manuell weiter") { onDecline() }.buttonStyle(SecondaryButtonStyle())
        }
        .padding(24)
        .lumaBackground()
        .interactiveDismissDisabled()
    }
}
