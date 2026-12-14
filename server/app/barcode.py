"""Barcode lookup. Codes stay strings so leading zeros are preserved."""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable, Optional

import httpx

from .config import Settings


def is_valid_barcode(code: str) -> bool:
    if len(code) not in (8, 12, 13) or not code.isascii() or not code.isdigit():
        return False
    digits = [int(c) for c in code]
    total = sum(d * (3 if i % 2 == 0 else 1) for i, d in enumerate(reversed(digits[:-1])))
    return (10 - total % 10) % 10 == digits[-1]


def map_open_food_facts(code: str, body: dict[str, Any]) -> Optional[dict[str, Any]]:
    """Maps an Open Food Facts product to FoodVersion. Missing values stay absent (unknown)."""
    if body.get("status") != 1:
        return None
    product = body.get("product") or {}
    n = product.get("nutriments") or {}
    mapping = {
        "energy_kcal": "energy-kcal_100g", "protein_g": "proteins_100g", "carbs_g": "carbohydrates_100g",
        "fat_g": "fat_100g", "fiber_g": "fiber_100g", "sugars_g": "sugars_100g",
        "saturated_fat_g": "saturated-fat_100g", "salt_g": "salt_100g",
    }
    nutrients = {key: float(n[src]) for key, src in mapping.items() if isinstance(n.get(src), (int, float))}
    return {
        "food": {
            "source": "off", "externalId": code, "version": str(product.get("rev", "1")),
            "name": product.get("product_name_de") or product.get("product_name") or code,
            "brand": product.get("brands") or None, "barcode": code, "preparation": "unknown",
            "basisAmount": 100, "basisUnit": "g", "aliases": [], "portions": [], "nutrients": nutrients,
            "attribution": "Open Food Facts (ODbL)",
        },
        "origin": "open_food_facts",
    }


@dataclass
class BarcodeService:
    fetch: Optional[Callable[[str], Optional[dict[str, Any]]]] = None

    @property
    def available(self) -> bool:
        return self.fetch is not None

    def lookup(self, code: str) -> Optional[dict[str, Any]]:
        return self.fetch(code) if self.fetch else None

    @classmethod
    def from_settings(cls, settings: Settings) -> "BarcodeService":
        if settings.barcode_provider != "openfoodfacts":
            return cls()

        def fetch(code: str) -> Optional[dict[str, Any]]:
            url = f"https://world.openfoodfacts.org/api/v2/product/{code}.json"
            with httpx.Client(timeout=8, headers={"User-Agent": "Luma-Beta/1.0"}) as client:
                response = client.get(url)
            if response.status_code == 404:
                return None
            response.raise_for_status()
            return map_open_food_facts(code, response.json())

        return cls(fetch)
