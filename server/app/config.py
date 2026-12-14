"""Server-side configuration. Model identifiers only come from environment variables."""
from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path


class UnsafeConfiguration(RuntimeError):
    pass


def _load_dotenv(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    if not path.exists():
        return values
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        values[key.strip()] = value.strip()
    return values


def _bool(value: str | None, default: bool) -> bool:
    if value is None or value == "":
        return default
    return value.strip().lower() in {"1", "true", "yes", "on"}


@dataclass(frozen=True)
class Settings:
    ai_api_key: str = ""
    beta_access_token: str = ""
    barcode_provider: str = ""
    rate_limit_per_minute: int = 20
    ai_provider: str = "openai"
    ai_api_type: str = "responses"
    ai_text_model: str = "gpt-6-luna"
    ai_text_reasoning_effort: str = "none"
    ai_vision_model: str = "gpt-6.1-terra"
    ai_vision_reasoning_effort: str = "low"
    ai_structured_outputs: bool = True
    ai_enable_automatic_escalation: bool = False
    ai_store_responses: bool = False
    ai_log_user_content: bool = False
    ai_text_timeout_seconds: float = 15
    ai_image_timeout_seconds: float = 30
    ai_benchmark_enabled: bool = False
    ai_benchmark_sol_model: str = "gpt-6.2-sol"
    ai_benchmark_astra_model: str = "gpt-6.3-astra"
    max_image_bytes: int = 4 * 1024 * 1024

    @property
    def ai_configured(self) -> bool:
        return bool(self.ai_api_key and self.beta_access_token)

    def validate(self) -> "Settings":
        """Rejects unsafe beta configurations at startup."""
        problems = []
        if self.ai_store_responses:
            problems.append("AI_STORE_RESPONSES must be false")
        if self.ai_log_user_content:
            problems.append("AI_LOG_USER_CONTENT must be false")
        if self.ai_enable_automatic_escalation:
            problems.append("AI_ENABLE_AUTOMATIC_ESCALATION must be false")
        if not self.ai_structured_outputs:
            problems.append("AI_STRUCTURED_OUTPUTS must be true")
        if self.ai_provider != "openai" or self.ai_api_type != "responses":
            problems.append("only AI_PROVIDER=openai with AI_API_TYPE=responses is supported")
        production_models = {self.ai_text_model, self.ai_vision_model}
        if production_models & {self.ai_benchmark_sol_model, self.ai_benchmark_astra_model}:
            problems.append("benchmark models must not be used in production routes")
        if problems:
            raise UnsafeConfiguration("; ".join(problems))
        return self

    @classmethod
    def from_env(cls, env: dict[str, str] | None = None) -> "Settings":
        source = {**_load_dotenv(Path(__file__).resolve().parent.parent / ".env"), **(env if env is not None else os.environ)}
        get = source.get
        return cls(
            ai_api_key=get("AI_API_KEY", ""),
            beta_access_token=get("BETA_ACCESS_TOKEN", ""),
            barcode_provider=get("BARCODE_PROVIDER", ""),
            rate_limit_per_minute=int(get("RATE_LIMIT_PER_MINUTE") or 20),
            ai_provider=get("AI_PROVIDER") or "openai",
            ai_api_type=get("AI_API_TYPE") or "responses",
            ai_text_model=get("AI_TEXT_MODEL") or "gpt-6-luna",
            ai_text_reasoning_effort=get("AI_TEXT_REASONING_EFFORT") or "none",
            ai_vision_model=get("AI_VISION_MODEL") or "gpt-6.1-terra",
            ai_vision_reasoning_effort=get("AI_VISION_REASONING_EFFORT") or "low",
            ai_structured_outputs=_bool(get("AI_STRUCTURED_OUTPUTS"), True),
            ai_enable_automatic_escalation=_bool(get("AI_ENABLE_AUTOMATIC_ESCALATION"), False),
            ai_store_responses=_bool(get("AI_STORE_RESPONSES"), False),
            ai_log_user_content=_bool(get("AI_LOG_USER_CONTENT"), False),
            ai_text_timeout_seconds=float(get("AI_TEXT_TIMEOUT_SECONDS") or 15),
            ai_image_timeout_seconds=float(get("AI_IMAGE_TIMEOUT_SECONDS") or 30),
            ai_benchmark_enabled=_bool(get("AI_BENCHMARK_ENABLED"), False),
            ai_benchmark_sol_model=get("AI_BENCHMARK_SOL_MODEL") or "gpt-6.2-sol",
            ai_benchmark_astra_model=get("AI_BENCHMARK_ASTRA_MODEL") or "gpt-6.3-astra",
        ).validate()
