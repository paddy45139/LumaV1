import json
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "data" / "importer"))
import import_catalog  # noqa: E402


def test_importer_builds_sqlite_manifest_and_rejects_implausible(tmp_path):
    manifest = import_catalog.run(ROOT / "data/importer/sample_input.csv", "test", "1", "synthetisch", tmp_path, "Synthetische Testdaten")
    assert manifest["rows"] == 4 and manifest["rejected"] == 1
    db = sqlite3.connect(tmp_path / "catalog-test.sqlite")
    hits = db.execute("SELECT id FROM food_fts WHERE food_fts MATCH 'hafer*'").fetchall()
    assert hits and hits[0][0] == "test:A@1"
    catalog = json.loads((tmp_path / "catalog-test.json").read_text())
    c = next(f for f in catalog["foods"] if f["externalId"] == "C")
    d = next(f for f in catalog["foods"] if f["externalId"] == "D")
    assert "magnesium_mg" not in c["nutrients"] and d["nutrients"]["magnesium_mg"] == 0
    assert next(f for f in catalog["foods"] if f["externalId"] == "B")["nutrients"]["fat_g"] == 2.5
