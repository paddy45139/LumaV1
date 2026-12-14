"""Catalog importer: normalized CSV (local path) -> versioned SQLite with FTS index + manifest + app JSON.

Usage:
  python3 data/importer/import_catalog.py --input foods.csv --source bls --version 4.0 \
      --license "<Lizenz laut Quelle>" --out data/build
The CSV columns: external_id,name,brand,barcode,preparation,basis_amount,basis_unit,aliases,category,attribution
plus any nutrient key from the register (energy_kcal, protein_g, ...). Empty cell = unknown, 0 = measured zero.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import json
import math
import os
import sqlite3
import tempfile
from datetime import datetime, timezone
from pathlib import Path

NUTRIENTS = {
    "energy_kcal": 900, "protein_g": 100, "carbs_g": 100, "fat_g": 100, "fiber_g": 100, "sugars_g": 100,
    "saturated_fat_g": 100, "salt_g": 100, "calcium_mg": 100000, "magnesium_mg": 100000, "iron_mg": 100000,
    "potassium_mg": 100000, "zinc_mg": 100000, "vitamin_c_mg": 100000, "vitamin_b12_ug": 100000, "vitamin_d_ug": 100000,
}
REQUIRED = ["energy_kcal", "protein_g", "carbs_g", "fat_g"]
PREPARATIONS = {"raw", "cooked", "dry", "fried", "unknown"}


def parse_row(row: dict[str, str], source: str, version: str, default_attribution: str) -> dict:
    basis = float(row.get("basis_amount") or 100)
    unit = (row.get("basis_unit") or "g").strip()
    prep = (row.get("preparation") or "unknown").strip()
    if not math.isfinite(basis) or basis <= 0 or unit not in {"g", "ml"} or prep not in PREPARATIONS:
        raise ValueError("invalid basis/preparation")
    nutrients = {}
    for key, limit in NUTRIENTS.items():
        raw = (row.get(key) or "").strip().replace(",", ".")
        if raw == "":
            continue
        value = float(raw)
        if not math.isfinite(value) or value < 0 or value * 100 / basis > limit:
            raise ValueError(f"implausible {key}")
        nutrients[key] = value
    missing = [k for k in REQUIRED if k not in nutrients]
    if missing:
        raise ValueError(f"missing {missing}")
    if sum(nutrients[k] for k in ("protein_g", "carbs_g", "fat_g")) * 100 / basis > 100:
        raise ValueError("macros exceed basis")
    name = (row.get("name") or "").strip()
    if not name or not (row.get("external_id") or "").strip():
        raise ValueError("missing id/name")
    return {
        "source": source, "externalId": row["external_id"].strip(), "version": version, "name": name,
        "brand": (row.get("brand") or "").strip() or None, "barcode": (row.get("barcode") or "").strip() or None,
        "preparation": prep, "basisAmount": basis, "basisUnit": unit,
        "aliases": [a.strip() for a in (row.get("aliases") or "").split("|") if a.strip()],
        "portions": [], "nutrients": nutrients, "category": (row.get("category") or "").strip() or None,
        "attribution": (row.get("attribution") or "").strip() or default_attribution,
    }


def run(input_path: Path, source: str, version: str, license_text: str, out: Path, attribution: str) -> dict:
    out.mkdir(parents=True, exist_ok=True)
    checksum = hashlib.sha256(input_path.read_bytes()).hexdigest()
    foods, rejected = [], []
    with input_path.open(encoding="utf-8-sig", newline="") as handle:
        for line, row in enumerate(csv.DictReader(handle), start=2):
            try:
                foods.append(parse_row(row, source, version, attribution))
            except (ValueError, KeyError) as exc:
                rejected.append({"line": line, "reason": str(exc)})
    if not foods:
        raise SystemExit("no valid rows; nothing replaced")

    fd, tmp = tempfile.mkstemp(suffix=".sqlite", dir=out)
    os.close(fd)
    db = sqlite3.connect(tmp)
    db.executescript("""
        CREATE TABLE food(id TEXT PRIMARY KEY, json TEXT NOT NULL, barcode TEXT);
        CREATE VIRTUAL TABLE food_fts USING fts5(id UNINDEXED, name, aliases, brand, tokenize='unicode61 remove_diacritics 2');
        CREATE TABLE manifest(key TEXT PRIMARY KEY, value TEXT);
    """)
    for food in foods:
        fid = f"{food['source']}:{food['externalId']}@{food['version']}"
        db.execute("INSERT INTO food VALUES (?,?,?)", (fid, json.dumps(food, ensure_ascii=False), food["barcode"]))
        db.execute("INSERT INTO food_fts VALUES (?,?,?,?)", (fid, food["name"], " ".join(food["aliases"]), food["brand"] or ""))
    manifest = {
        "source": source, "version": version, "importedAt": datetime.now(timezone.utc).isoformat(), "license": license_text,
        "inputSha256": checksum, "rows": len(foods), "rejected": len(rejected), "rejectedRows": rejected[:200],
    }
    db.executemany("INSERT INTO manifest VALUES (?,?)", [(k, json.dumps(v)) for k, v in manifest.items()])
    db.commit()
    count = db.execute("SELECT count(*) FROM food").fetchone()[0]
    db.close()
    if count != len(foods):
        os.remove(tmp)
        raise SystemExit("validation failed; nothing replaced")
    os.replace(tmp, out / f"catalog-{source}.sqlite")
    catalog = {"schemaVersion": 1, "source": source, "version": version, "license": license_text, "isDemo": False, "foods": foods}
    (out / f"catalog-{source}.json").write_text(json.dumps(catalog, ensure_ascii=False, indent=1), encoding="utf-8")
    (out / f"manifest-{source}.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    return manifest


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--input", type=Path, required=True)
    p.add_argument("--source", required=True)
    p.add_argument("--version", required=True)
    p.add_argument("--license", required=True)
    p.add_argument("--attribution", default="")
    p.add_argument("--out", type=Path, default=Path("data/build"))
    a = p.parse_args()
    print(json.dumps(run(a.input, a.source, a.version, a.license, a.out, a.attribution or a.source), indent=2))


if __name__ == "__main__":
    main()
