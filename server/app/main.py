"""Luma AI gateway: stateless, logs only technical metadata."""
from __future__ import annotations

import logging
from starlette.concurrency import run_in_threadpool
import time
import uuid
from collections import defaultdict, deque
from typing import Optional

from fastapi import Depends, FastAPI, File, Form, Header, Request, UploadFile
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from pydantic import ValidationError
from starlette.exceptions import HTTPException as StarletteHTTPException

from .barcode import BarcodeService, is_valid_barcode
from .config import Settings
from .errors import GatewayError
from .providers import Metrics, OpenAIResponsesProvider, Provider, ProviderError, ProviderRequest
from .router import TaskType, resolve
from .schemas import SCHEMA_VERSION, DraftResponse, Health, ModelDraft, ParseRequest

log = logging.getLogger("luma.gateway")
CONSENT_TEXT = "text-v1"
CONSENT_PHOTO = "photo-v1"

PROVIDER_ERRORS = {
    "timeout": GatewayError(504, "timeout"),
    "refusal": GatewayError(502, "refusal", "Die Analyse konnte diese Eingabe nicht verarbeiten. Bitte manuell fortfahren."),
    "incomplete": GatewayError(502, "incomplete_output"),
    "invalid_output": GatewayError(502, "invalid_provider_response"),
    "model_unavailable": GatewayError(503, "model_unavailable"),
    "rate_limited": GatewayError(429, "provider_rate_limited"),
    "upstream": GatewayError(502, "upstream_error"),
}


class RateLimiter:
    def __init__(self, per_minute: int):
        self.per_minute = per_minute
        self.hits: dict[str, deque[float]] = defaultdict(deque)

    def check(self, key: str) -> None:
        now = time.monotonic()
        window = self.hits[key]
        while window and now - window[0] > 60:
            window.popleft()
        if len(window) >= self.per_minute:
            raise GatewayError(429, "rate_limited")
        window.append(now)


def create_app(settings: Settings | None = None, provider: Provider | None = None, barcode: BarcodeService | None = None) -> FastAPI:
    settings = settings or Settings.from_env()
    if provider is None and settings.ai_api_key:
        provider = OpenAIResponsesProvider(settings.ai_api_key)
    barcode = barcode or BarcodeService.from_settings(settings)
    limiter = RateLimiter(settings.rate_limit_per_minute)
    metrics = Metrics()

    app = FastAPI(title="Luma Gateway", version="1.0.0", docs_url=None, redoc_url=None)
    app.state.metrics = metrics

    def request_id_of(request: Request) -> str:
        return getattr(request.state, "request_id", "") or str(uuid.uuid4())

    @app.middleware("http")
    async def metadata_logging(request: Request, call_next):
        request.state.request_id = str(uuid.uuid4())
        started = time.perf_counter()
        response = await call_next(request)
        route = request.scope.get("route")
        template = getattr(route, "path", "unmatched")
        # Only template path, status and duration. Never bodies, codes, images or tokens.
        log.info("route=%s status=%s ms=%.0f rid=%s", template, response.status_code, (time.perf_counter() - started) * 1000, request.state.request_id)
        return response

    @app.exception_handler(GatewayError)
    async def gateway_error(request: Request, exc: GatewayError):
        return JSONResponse(exc.body(request_id_of(request)), status_code=exc.status)

    @app.exception_handler(RequestValidationError)
    async def validation_error(request: Request, exc: RequestValidationError):
        return JSONResponse(GatewayError(400, "invalid_input").body(request_id_of(request)), status_code=400)

    @app.exception_handler(StarletteHTTPException)
    async def http_error(request: Request, exc: StarletteHTTPException):
        code = {404: "not_found", 405: "method_not_allowed"}.get(exc.status_code, "error")
        return JSONResponse(GatewayError(exc.status_code, code).body(request_id_of(request)), status_code=exc.status_code)

    def authorize(authorization: Optional[str] = Header(default=None)) -> str:
        if not settings.ai_configured or provider is None:
            raise GatewayError(503, "not_configured")
        return authorize_beta(authorization)

    def authorize_beta(authorization: Optional[str] = Header(default=None)) -> str:
        if not settings.beta_access_token:
            raise GatewayError(503, "not_configured")
        expected = f"Bearer {settings.beta_access_token}"
        if authorization is None or not _constant_eq(authorization, expected):
            raise GatewayError(401, "unauthorized")
        limiter.check(authorization)
        return authorization

    def require_consent(value: Optional[str], expected: str) -> None:
        if value != expected:
            raise GatewayError(400, "consent_missing", "Für diese Analyse fehlt die Einwilligung.")

    def run(task: TaskType, request_id: uuid.UUID, revision: int, text: str, items: list[dict], image: bytes | None) -> dict:
        route = resolve(task, settings)
        started = time.perf_counter()
        try:
            result = provider.complete(ProviderRequest(route=route, text=text, items=items, image_jpeg=image))
        except ProviderError as exc:
            metrics.record(task.value, route.model, started, error=exc.kind)
            raise PROVIDER_ERRORS[exc.kind] from None
        try:
            draft = ModelDraft.model_validate(result.output)
        except ValidationError:
            metrics.record(task.value, route.model, started, result.input_tokens, result.output_tokens, error="schema")
            raise GatewayError(502, "invalid_provider_response") from None
        _check_ids(draft)
        if task is TaskType.PHOTO:
            for item in draft.items:
                if item.origin == "stated":
                    item.origin = "estimated"
        metrics.record(task.value, route.model, started, result.input_tokens, result.output_tokens)
        return DraftResponse(requestId=request_id, revision=revision, **draft.model_dump()).model_dump(mode="json")

    @app.get("/health", response_model=Health)
    def health():
        return {"status": "ok", "schemaVersion": SCHEMA_VERSION, "aiConfigured": settings.ai_configured}

    @app.post("/v1/parse", response_model=DraftResponse)
    def parse(body: ParseRequest, _: str = Depends(authorize), x_luma_consent: Optional[str] = Header(default=None)):
        require_consent(x_luma_consent, CONSENT_TEXT)
        items = [{**item.model_dump(), "origin": "stated" if item.origin == "manual" else item.origin} for item in body.items]
        return run(TaskType.TEXT, body.requestId, body.revision, body.text, items, None)

    @app.post("/v1/photo", response_model=DraftResponse)
    async def photo(
        requestId: uuid.UUID = Form(...),
        revision: int = Form(..., ge=0),
        locale: str = Form(...),
        image: UploadFile = File(...),
        hint: Optional[str] = Form(default=None, max_length=300),
        _: str = Depends(authorize),
        x_luma_consent: Optional[str] = Header(default=None),
    ):
        require_consent(x_luma_consent, CONSENT_PHOTO)
        if locale != "de-DE":
            raise GatewayError(400, "invalid_input")
        if image.content_type != "image/jpeg":
            raise GatewayError(415, "unsupported_media_type")
        data = await image.read(settings.max_image_bytes + 1)
        if len(data) > settings.max_image_bytes:
            raise GatewayError(413, "payload_too_large")
        if not data.startswith(b"\xff\xd8\xff"):
            raise GatewayError(415, "unsupported_media_type")
        return await run_in_threadpool(run, TaskType.PHOTO, requestId, revision, hint or "", [], data)

    @app.get("/v1/barcodes/{code}")
    def barcode_lookup(code: str, _: str = Depends(authorize_beta)):
        if not is_valid_barcode(code):
            raise GatewayError(400, "invalid_barcode", "Dieser Barcode ist ungültig.")
        if not barcode.available:
            raise GatewayError(503, "barcode_not_configured")
        product = barcode.lookup(code)
        if product is None:
            raise GatewayError(404, "barcode_unknown", "Produkt nicht gefunden. Du kannst es selbst anlegen.")
        return product

    return app


def _constant_eq(a: str, b: str) -> bool:
    import hmac

    return hmac.compare_digest(a.encode(), b.encode())


def _check_ids(draft: ModelDraft) -> None:
    ids = [item.id for item in draft.items]
    if len(ids) != len(set(ids)):
        raise GatewayError(502, "invalid_provider_response")


def app_factory() -> FastAPI:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(message)s")
    logging.getLogger("uvicorn.access").disabled = True
    logging.getLogger("httpx").setLevel(logging.WARNING)
    return create_app()
