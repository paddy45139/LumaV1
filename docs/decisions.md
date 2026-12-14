# Entscheidungen

| # | Entscheidung | Begründung |
|---|---|---|
| D1 | Fachlogik in `LumaCore` (reines Swift-Paket, ohne UIKit/SwiftData) | Unter Linux und macOS testbar; App-Schicht bleibt dünn. |
| D2 | Decimal für alle Nährwertberechnungen; Rundung nur bei Anzeige | Exakte Fixtures F1–F6, keine Rundungsdrift. |
| D3 | Fehlender Nährwert = Schlüssel fehlt; gemessene Null = `0` | Unbekannt ≠ 0 (F3/F4); Anzeige „mind. … · n Angabe(n) fehlen“. |
| D4 | Nährstoff-Snapshot pro Zutat beim Speichern (`snapshotData`, `foodData`) | Historische Mahlzeiten ändern sich nicht durch Katalog-Updates. |
| D5 | Lokaler Tag als `yyyy-MM-dd` + Zeitzone an der Mahlzeit | DST-sicher, Reisen verschieben keine Tage. |
| D6 | Wochendurchschnitt pro Nährstoff mit eigenem Nenner (nur abgeschlossene, vollständige Tage), ab 3 Tagen | F6; ehrliche Mittelwerte. |
| D7 | Draft mit Revision + Request-ID; veraltete Antworten werden verworfen | Keine Überschreibung neuer Nutzeränderungen. |
| D8 | KI gibt immer die vollständige Liste zurück; App diffed lokal (geändert/neu/entfernt) und behält unveränderte Zeilen | Gezielte Korrekturen ohne Neuaufbau. |
| D9 | Modellwahl ausschließlich serverseitig (Luna Text/none, Terra Foto/low), keine automatische Eskalation, kein Retry | Kosten- und Datenschutzkontrolle; Sol/Astra nur im Benchmark. |
| D10 | `store:false`, keine Inhaltslogs, nur Metriken (Route, Dauer, Tokens) | Datenschutz. |
| D11 | Demo-Modus = deterministischer lokaler Phrasen-Parser + Demo-Katalog; Foto nur Beispielbild | Vorführbar ohne Schlüssel, ohne vorgetäuschte Live-Analyse. |
| D12 | Speech nur on-device (`requiresOnDeviceRecognition`) | Audio verlässt das Gerät nie. |
| D13 | Xcode-Projekt mit synchronisierten Ordnern (objectVersion 77), generiert via `tools/gen_xcodeproj.py` | Unter Linux erzeugbar, keine Dateilisten-Konflikte. |
| D14 | Rezept = Vorlage mit Versionen; geloggte Mahlzeit enthält skalierte Zutaten + `recipeVersionRef`, nie Elternwerte | Keine Doppelzählung (F5), Änderungen wirken nur künftig. |
