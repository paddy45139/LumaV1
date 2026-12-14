# Luma – KI-Ernährungstracker (MLP v1.1)

Native iPhone-App (SwiftUI, SwiftData, Swift Charts, Speech, VisionKit) + FastAPI-Gateway (OpenAI Responses API, strict structured outputs).
Nährwerte berechnet ausschließlich die App deterministisch aus versionierten Lebensmitteldaten; die KI liefert nur Lebensmittel, Mengen und Korrekturen.

## Struktur
| Pfad | Inhalt |
|---|---|
| `ios/Luma.xcodeproj` | Xcode-Projekt (Xcode 16+, iOS 17+), Scheme `Luma` |
| `ios/Luma` | App: `App/` (Composition Root), `Design/`, `Data/` (SwiftData, Gateway-/Demo-Client, Speech, Kamera), `Features/` (Screens) |
| `ios/LumaCore` | Reines Swift-Paket: Rechner, Validierung, Tage/Wochen, Matching, Draft/Korrekturen, Insights, Export, Demo-Parser |
| `ios/LumaTests`, `ios/LumaUITests` | Persistenz- und UI-Tests (Xcode) |
| `server/` | FastAPI-Gateway, Modell-Router, Benchmark-Runner (Dry-Run) |
| `data/importer` | CSV → versionierte SQLite (FTS5) + Manifest + App-JSON |
| `contracts/` | OpenAPI + Beispiel-Payloads |
| `docs/` | Spezifikation, Referenzbild, [Abnahme](docs/acceptance.md), [Entscheidungen](docs/decisions.md) |

## Start
**Tests (Linux/macOS):**
```bash
swift test --package-path ios/LumaCore            # 27 Tests (F1–F6, Validierung, Perioden, Drafts, Demo-Parser)
pip install -r server/requirements.txt && (cd server && python -m pytest -q)   # 39 Tests
```
**iOS:** `open ios/Luma.xcodeproj`, Team unter Signing wählen, Scheme `Luma`, iPhone-Simulator starten.
- `Debug` = **Demo-Modus** (`LUMA_MODE=demo`): offline, eigener Store, keine Schlüssel, Kennzeichnung „Demo · Beispieldaten“. Fotoanalyse nur mit dem Beispielbild.
- `Release` = **Live** (`LUMA_MODE=live`): Gateway-URL in `ios/Config/Local.xcconfig` (`LUMA_GATEWAY_URL = https:/$()/…/`), Beta-Zugangscode in Einstellungen (Keychain). Kein stiller Demo-Fallback.

**Gateway:**
```bash
cd server && cp .env.example .env   # AI_API_KEY, BETA_ACCESS_TOKEN setzen (nie committen)
set -a; . ./.env; set +a; uvicorn --factory app.main:app_factory --port 8000
```
Ohne Schlüssel antwortet `/health` mit `aiConfigured:false`; Analyse-Routen liefern `503 ai_not_configured`, die App bleibt manuell nutzbar.

**Katalog-Import (z. B. BLS nach Lizenzprüfung):**
```bash
python3 data/importer/import_catalog.py --input bls.csv --source bls --version 4.0 --license "…" --out data/build
cp data/build/catalog-bls.json ios/Luma/Resources/Catalog.json   # ersetzt automatisch den Demo-Katalog
```

**Benchmark (Sol/Astra, nur Vergleich):** `python3 server/benchmark/runner.py --corpus server/benchmark/sample_corpus.json` (Dry-Run, keine Kosten).

Status und offene Punkte: siehe [docs/acceptance.md](docs/acceptance.md).
