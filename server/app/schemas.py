"""Versioned contract meal_draft_v1. The model never returns nutrient values."""
from __future__ import annotations

from typing import Literal, Optional
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

SCHEMA_VERSION = "meal_draft_v1"

Unit = Literal["g", "ml", "piece", "tsp", "tbsp", "portion"]
PreparationT = Literal["raw", "cooked", "dry", "fried", "unknown"]
OriginT = Literal["stated", "estimated", "unknown"]


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=False)


class DraftItem(Strict):
    id: str = Field(min_length=1, max_length=64)
    query: str = Field(min_length=1, max_length=120)
    quantity: Optional[float] = Field(gt=0, allow_inf_nan=False)
    unit: Optional[Unit]
    preparation: PreparationT
    origin: OriginT
    needsReview: bool


class ClientDraftItem(DraftItem):
    """Client may send 'manual' origin for user-edited rows; mapped to 'stated' before the model call."""
    origin: Literal["stated", "estimated", "unknown", "manual"]
    quantity: Optional[float] = Field(default=None, gt=0, allow_inf_nan=False)
    unit: Optional[Unit] = None


class ParseRequest(Strict):
    requestId: UUID
    revision: int = Field(ge=0)
    locale: Literal["de-DE"]
    text: str = Field(min_length=1, max_length=2000)
    items: list[ClientDraftItem] = Field(max_length=30)


class ModelDraft(Strict):
    """Exactly what the model must output (validated before delivery)."""
    title: str = Field(max_length=80)
    items: list[DraftItem] = Field(max_length=30)
    question: Optional[str] = Field(max_length=200)


class DraftResponse(ModelDraft):
    requestId: UUID
    revision: int


class ErrorBody(Strict):
    code: str
    message: str
    retryable: bool
    requestId: str


class Health(Strict):
    status: Literal["ok"]
    schemaVersion: str
    aiConfigured: bool


def _nullable(schema: dict) -> dict:
    s = dict(schema)
    s["type"] = [schema["type"], "null"]
    if "enum" in s:
        s["enum"] = [*schema["enum"], None]
    return s


ITEM_JSON_SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "required": ["id", "query", "quantity", "unit", "preparation", "origin", "needsReview"],
    "properties": {
        "id": {"type": "string"},
        "query": {"type": "string"},
        "quantity": _nullable({"type": "number"}),
        "unit": _nullable({"type": "string", "enum": ["g", "ml", "piece", "tsp", "tbsp", "portion"]}),
        "preparation": {"type": "string", "enum": ["raw", "cooked", "dry", "fried", "unknown"]},
        "origin": {"type": "string", "enum": ["stated", "estimated", "unknown"]},
        "needsReview": {"type": "boolean"},
    },
}

MEAL_DRAFT_JSON_SCHEMA = {
    "type": "object",
    "additionalProperties": False,
    "required": ["title", "items", "question"],
    "properties": {
        "title": {"type": "string"},
        "items": {"type": "array", "items": ITEM_JSON_SCHEMA},
        "question": _nullable({"type": "string"}),
    },
}
