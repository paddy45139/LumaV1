# Abnahme – Stand dieses PRs

Legende: ✅ automatisiert verifiziert · 🟡 implementiert, nicht ausgeführt (benötigt Xcode/Gerät) · ⛔ offen

Verifiziert in dieser Umgebung (Linux): `swift test` LumaCore 32/32, `pytest` Server 39/39. **Kein iOS-Build, Simulator oder Gerät wurde in dieser Sitzung ausgeführt**; die GitHub-Action `ios` (macos-15) baut und führt `LumaTests` aus.

## Fixtures & Fachlogik
| ID | Kriterium | Status | Nachweis |
|---|---|---|---|
| F1–F5 | Rechner, unbekannt vs. 0, Rezeptportion | ✅ | `CalculatorTests` |
| F6 | Wochennenner, Top-Quelle | ✅ | `AggregationTests` |
| – | Validierung, Einheiten roh/gekocht, Stück nur mit Portion | ✅ | `CalculatorTests`, `DraftTests` |
| – | DST/Wochengrenzen, Zielversionen | ✅ | `AggregationTests` |
| – | Korrektur ändert nur betroffene Zeile, Undo, veraltete Antwort, Doppel-Speichern | ✅ | `DraftTests`, `PersistenceTests` 🟡 |
| – | Demo-Sätze (Frühstück + „nur ein Ei und zusätzlich eine Banane“, F1→F2, Avocado 60 g / halbe) | ✅ | `DemoParserTests` |
| – | Import: FTS, Manifest, Ablehnung unplausibler Zeilen, atomarer Austausch | ✅ | `test_importer.py` |

## Gateway
| Kriterium | Status | Nachweis |
|---|---|---|
| Luna/Terra-Routing, Reasoning none/low, `store:false`, strict schema | ✅ | `test_gateway.py` |
| Client kann Modell/Endpoint nicht wählen; Sol/Astra nie produktiv | ✅ | `test_gateway.py` |
| Einwilligungs-Header, Auth, Ratenlimit, Größen-/Formatprüfung | ✅ | `test_gateway.py` |
| Fehlerformat `code/message/retryable/requestId`, Timeout ohne Retry | ✅ | `test_gateway.py` |
| Keine Inhalte in Logs | ✅ | `test_gateway.py` |
| Benchmark Dry-Run mit Kostenprojektion | ✅ | `test_benchmark.py` |
| Echte OpenAI-Anfrage (GPT-6 Luna/Terra) | ⛔ | kein Schlüssel in dieser Sitzung |
| Open Food Facts live | ⛔ | nur Mapping getestet |

## App (S01–S11)
| Screen / Ablauf | Status |
|---|---|
| S01 Onboarding (Fokus, Ziele optional, Datenschutz, Überspringen) | 🟡 |
| S02 Heute (Energiebogen, Makro-/Fokusbalken, Mahlzeiten, Tag abschließen, Tag wechseln) | 🟡 |
| S03 Eintragen (Sprechen/Foto/Barcode/Suchen/Gerichte/Text, Long-Press = Sprechen) | 🟡 |
| S04 Sprache on-device, 60 s, Fallback Tippen bei verweigerter Berechtigung | 🟡 |
| S05 Foto (Kamera/Mediathek, ≤1600 px, ohne Metadaten), Barcode (VisionKit + manuell) | 🟡 |
| S06 Prüfen (Mengen, Einheit, Zustand, Alternativen, Korrektur Text/Sprache, Undo, Hervorhebung, Abbrechen, Einwilligung) | 🟡 |
| S07 Suche, Mengenblatt, eigenes Lebensmittel (Validierung) | 🟡 |
| S08 Mahlzeit-Detail (alle Nährstoffe, Quellen, Bearbeiten/Duplizieren/Verschieben/Löschen) | 🟡 |
| S09/S10 Rückblick + Nährstoffdetail (Charts, Nenner-Erklärung) | 🟡 |
| S11 Einstellungen (Ziele versioniert, Einwilligungen widerrufen, Export, Alles löschen, Lizenzen) | 🟡 |
| SwiftData-Schema V1 + Migrationsplan, atomare Speicherung | 🟡 `PersistenceTests` |
| UI-Tests Onboarding + Text→Speichern (Demo) | 🟡 `LumaUITests` |
| Dark Mode / Dynamic Type / VoiceOver-Labels | 🟡 umgesetzt, nicht geprüft |
| Screenshots Simulator | ⛔ |

## Bekannte Grenzen / offen
- iOS-Code ist nicht kompiliert worden (kein macOS hier). Erster CI-Lauf kann Compiler-Korrekturen erfordern.
- Demo-Katalog: 25 gerundete Richtwerte, **nicht** BLS-verifiziert. Echter BLS-Import + 100 Lebensmittel stehen aus (Lizenzprüfung durch dich).
- GPT-6-Modellnamen und Preise sind laut Spezifikation konfiguriert, aber nicht live geprüft.
- Kein App-Icon-Bild, keine Lokalisierungsdatei (Texte inline Deutsch).
- Barcode-Lookup sendet nur den Code an das Gateway (kein Einwilligungsdialog).
