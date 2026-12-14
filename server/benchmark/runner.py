"""Model comparison runner, separate from the production gateway.

Default is a dry run without network calls. Paid runs require AI_BENCHMARK_ENABLED=true,
--allow-paid, a corpus file and --budget-usd. Cost is projected before the first call.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from app.config import Settings  # noqa: E402

# USD per 1M tokens (input, output) from developers.openai.com/api/docs/pricing, checked 2026-12-14.
PRICES = {"gpt-6-luna": (0.10, 0.50), "gpt-6.1-terra": (1.00, 5.00)}
EST_TOKENS = {"text": (900, 250), "photo": (2200, 300)}


def project_cost(models: list[str], corpus: list[dict]) -> dict[str, float | None]:
    projection: dict[str, float | None] = {}
    for model in models:
        if model not in PRICES:
            projection[model] = None
            continue
        pin, pout = PRICES[model]
        total = 0.0
        for case in corpus:
            tin, tout = EST_TOKENS["photo" if case.get("image") else "text"]
            total += tin / 1e6 * pin + tout / 1e6 * pout
        projection[model] = round(total, 4)
    return projection


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--corpus", type=Path, required=True)
    parser.add_argument("--budget-usd", type=float, default=0.0)
    parser.add_argument("--allow-paid", action="store_true")
    parser.add_argument("--out", type=Path, default=Path("benchmark-results"))
    args = parser.parse_args(argv)

    settings = Settings.from_env()
    models = [settings.ai_text_model, settings.ai_vision_model, settings.ai_benchmark_sol_model, settings.ai_benchmark_astra_model]
    corpus = json.loads(args.corpus.read_text(encoding="utf-8"))
    projection = project_cost(models, corpus)
    args.out.mkdir(parents=True, exist_ok=True)
    report = {"dryRun": True, "cases": len(corpus), "projectedUsd": projection, "budgetUsd": args.budget_usd}

    paid = args.allow_paid and settings.ai_benchmark_enabled and os.environ.get("AI_API_KEY")
    if paid:
        known = [v for v in projection.values() if v is not None]
        if None in projection.values():
            report["stopped"] = "price unknown for at least one model; add prices with date before paid run"
        elif sum(known) > args.budget_usd:
            report["stopped"] = "projected cost exceeds budget"
        else:
            report["stopped"] = "paid execution not implemented in this beta; run manually after approval"
    for model in models:
        (args.out / f"{model}.json").write_text(json.dumps({"model": model, **report}, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
