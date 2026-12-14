import json
import logging
import uuid

import httpx
import pytest
from fastapi.testclient import TestClient

from app.barcode import BarcodeService, is_valid_barcode, map_open_food_facts
from app.config import Settings, UnsafeConfiguration
from app.main import create_app
from app.providers import OpenAIResponsesProvider, ProviderError, RecordingProvider
from app.router import TaskType, UnknownTask, resolve

TOKEN = "test-token"
AUTH = {"Authorization": f"Bearer {TOKEN}", "X-Luma-Consent": "text-v1"}
PHOTO_AUTH = {"Authorization": f"Bearer {TOKEN}", "X-Luma-Consent": "photo-v1"}
JPEG = b"\xff\xd8\xff\xe0" + b"0" * 100

F1 = {"title": "Haferflocken mit Joghurt", "question": None, "items": [
    {"id": "a", "query": "Haferflocken", "quantity": 60, "unit": "g", "preparation": "dry", "origin": "stated", "needsReview": False},
    {"id": "b", "query": "Naturjoghurt", "quantity": 150, "unit": "g", "preparation": "unknown", "origin": "stated", "needsReview": False},
]}


def settings(**overrides):
    base = dict(ai_api_key="sk-test", beta_access_token=TOKEN, rate_limit_per_minute=20)
    base.update(overrides)
    return Settings(**base).validate()


def client(provider=None, **overrides):
    provider = provider if provider is not None else RecordingProvider()
    return TestClient(create_app(settings(**overrides), provider, BarcodeService())), provider


def parse_body(text="60 Gramm Haferflocken und 150 Gramm Naturjoghurt", items=None, revision=0):
    return {"requestId": str(uuid.uuid4()), "revision": revision, "locale": "de-DE", "text": text, "items": items or []}


def test_health_has_no_secrets():
    c, _ = client()
    r = c.get("/health")
    assert r.status_code == 200
    assert r.json() == {"status": "ok", "schemaVersion": "meal_draft_v1", "aiConfigured": True}
    assert "sk-test" not in r.text


def test_a21_text_uses_luna_once_with_strict_schema_and_store_false():
    c, p = client(RecordingProvider([F1]))
    body = parse_body()
    r = c.post("/v1/parse", json=body, headers=AUTH)
    assert r.status_code == 200
    data = r.json()
    assert data["requestId"] == body["requestId"] and data["revision"] == 0
    assert [i["id"] for i in data["items"]] == ["a", "b"]
    assert len(p.calls) == 1
    call = p.calls[0]
    assert call["model"] == "gpt-6-luna"
    assert call["reasoning"] == {"effort": "none"}
    assert call["store"] is False
    fmt = call["text"]["format"]
    assert fmt["type"] == "json_schema" and fmt["strict"] is True and fmt["name"] == "meal_draft_v1"
    assert fmt["schema"]["additionalProperties"] is False
    assert set(fmt["schema"]["required"]) == {"title", "items", "question"}
    assert all(part["type"] != "input_image" for part in call["input"][0]["content"])


def test_a03_correction_sends_only_current_items_and_keeps_ids():
    corrected = json.loads(json.dumps(F1))
    corrected["items"][0]["quantity"] = 40
    c, p = client(RecordingProvider([corrected]))
    items = [{**F1["items"][0]}, {**F1["items"][1], "origin": "manual"}]
    r = c.post("/v1/parse", json=parse_body("Doch nur 40 Gramm Haferflocken", items, revision=1), headers=AUTH)
    assert r.status_code == 200
    assert r.json()["items"][0]["quantity"] == 40
    sent = json.loads(p.calls[0]["input"][0]["content"][0]["text"])
    assert sent["items"][1]["origin"] == "stated"
    assert set(sent) == {"text", "items"}


def test_a22_photo_uses_terra_low_once_and_marks_estimates():
    c, p = client(RecordingProvider([F1]))
    form = {"requestId": str(uuid.uuid4()), "revision": "0", "locale": "de-DE", "hint": "Bowl"}
    r = c.post("/v1/photo", data=form, files={"image": ("m.jpg", JPEG, "image/jpeg")}, headers=PHOTO_AUTH)
    assert r.status_code == 200, r.text
    assert all(i["origin"] == "estimated" for i in r.json()["items"])
    assert len(p.calls) == 1
    assert p.calls[0]["model"] == "gpt-6.1-terra" and p.calls[0]["reasoning"] == {"effort": "low"}
    assert any(part["type"] == "input_image" for part in p.calls[0]["input"][0]["content"])


@pytest.mark.parametrize("extra", [{"model": "gpt-6.3-astra"}, {"reasoning": {"effort": "high"}}, {"apiBase": "http://evil"}])
def test_a23_client_model_fields_rejected_without_call(extra):
    c, p = client()
    r = c.post("/v1/parse", json={**parse_body(), **extra}, headers=AUTH)
    assert r.status_code == 400
    assert r.json()["code"] == "invalid_input"
    assert p.calls == []


def test_a23_unknown_route_and_task():
    c, p = client()
    r = c.post("/v1/coach", json={}, headers=AUTH)
    assert r.status_code == 404 and set(r.json()) == {"code", "message", "retryable", "requestId"}
    with pytest.raises(UnknownTask):
        resolve("COACH", settings())
    assert p.calls == []


def test_a23_missing_consent_no_call():
    c, p = client()
    r = c.post("/v1/parse", json=parse_body(), headers={"Authorization": f"Bearer {TOKEN}"})
    assert r.status_code == 400 and r.json()["code"] == "consent_missing"
    r = c.post("/v1/photo", data={"requestId": str(uuid.uuid4()), "revision": "0", "locale": "de-DE"},
               files={"image": ("m.jpg", JPEG, "image/jpeg")}, headers=AUTH)
    assert r.json()["code"] == "consent_missing"
    assert p.calls == []


def test_a23_sol_and_astra_never_routed():
    s = settings()
    models = {resolve(t, s).model for t in TaskType}
    assert models == {"gpt-6-luna", "gpt-6.1-terra"}
    with pytest.raises(UnsafeConfiguration):
        settings(ai_text_model="gpt-6.2-sol")


def test_a18_auth_missing_or_wrong():
    c, p = client()
    assert c.post("/v1/parse", json=parse_body()).status_code == 401
    assert c.post("/v1/parse", json=parse_body(), headers={**AUTH, "Authorization": "Bearer nope"}).status_code == 401
    assert p.calls == []


def test_not_configured_returns_503_without_call():
    p = RecordingProvider()
    c = TestClient(create_app(Settings(ai_api_key="", beta_access_token=""), p, BarcodeService()))
    r = c.post("/v1/parse", json=parse_body(), headers=AUTH)
    assert r.status_code == 503 and r.json()["code"] == "not_configured"
    assert p.calls == []


def test_a18_image_too_large_and_wrong_format_rejected_before_provider():
    c, p = client(max_image_bytes=1000)
    form = {"requestId": str(uuid.uuid4()), "revision": "0", "locale": "de-DE"}
    r = c.post("/v1/photo", data=form, files={"image": ("m.jpg", JPEG + b"0" * 2000, "image/jpeg")}, headers=PHOTO_AUTH)
    assert r.status_code == 413
    r = c.post("/v1/photo", data=form, files={"image": ("m.png", b"\x89PNG....", "image/png")}, headers=PHOTO_AUTH)
    assert r.status_code == 415
    r = c.post("/v1/photo", data=form, files={"image": ("m.jpg", b"notjpeg", "image/jpeg")}, headers=PHOTO_AUTH)
    assert r.status_code == 415
    assert p.calls == []


@pytest.mark.parametrize("bad", [
    {"title": "x", "items": [], "question": None, "kcal": 500},
    {"title": "x", "items": [{**F1["items"][0], "energy_kcal": 300}], "question": None},
    {"title": "x", "items": [{**F1["items"][0], "quantity": -5}], "question": None},
    {"title": "x", "items": [F1["items"][0], F1["items"][0]], "question": None},
    {"items": []},
])
def test_a05_a18_manipulated_model_output_is_502(bad):
    c, _ = client(RecordingProvider([bad]))
    r = c.post("/v1/parse", json=parse_body(), headers=AUTH)
    assert r.status_code == 502
    assert r.json()["retryable"] is True
    assert "kcal" not in r.text


@pytest.mark.parametrize("kind,status", [("timeout", 504), ("refusal", 502), ("incomplete", 502), ("model_unavailable", 503), ("rate_limited", 429)])
def test_provider_failures_map_to_uniform_errors_single_call(kind, status):
    p = RecordingProvider([ProviderError(kind)])
    c, _ = client(p)
    r = c.post("/v1/parse", json=parse_body(), headers=AUTH)
    assert r.status_code == status
    assert set(r.json()) == {"code", "message", "retryable", "requestId"}
    assert len(p.calls) == 1


def test_a15_rate_limit():
    c, p = client(RecordingProvider([F1, F1]), rate_limit_per_minute=2)
    for _ in range(2):
        assert c.post("/v1/parse", json=parse_body(), headers=AUTH).status_code == 200
    r = c.post("/v1/parse", json=parse_body(), headers=AUTH)
    assert r.status_code == 429 and r.json()["retryable"] is True
    assert len(p.calls) == 2


def test_input_limits():
    c, p = client()
    assert c.post("/v1/parse", json=parse_body("x" * 2001), headers=AUTH).status_code == 400
    too_many = [{**F1["items"][0], "id": str(i)} for i in range(31)]
    assert c.post("/v1/parse", json=parse_body(items=too_many), headers=AUTH).status_code == 400
    assert c.post("/v1/parse", json={**parse_body(), "locale": "en-US"}, headers=AUTH).status_code == 400
    assert p.calls == []


def test_non_food_returns_empty_list_with_question():
    c, _ = client(RecordingProvider([{"title": "", "items": [], "question": "Ich erkenne kein Essen. Beschreibe das Gericht kurz."}]))
    r = c.post("/v1/parse", json=parse_body("Ein Auto"), headers=AUTH)
    assert r.status_code == 200 and r.json()["items"] == [] and r.json()["question"]


def test_a18_logs_contain_no_sensitive_data(caplog):
    c, _ = client(RecordingProvider([F1]))
    with caplog.at_level(logging.INFO, logger="luma.gateway"):
        c.post("/v1/parse", json=parse_body("Geheimer Satz Haferflocken"), headers=AUTH)
        c.get("/v1/barcodes/4006381333931")
    text = caplog.text
    assert "Haferflocken" not in text and TOKEN not in text and "4006381333931" not in text
    assert "route=/v1/parse status=200" in text


def test_unsafe_configuration_rejected():
    for flag in ("ai_store_responses", "ai_log_user_content", "ai_enable_automatic_escalation"):
        with pytest.raises(UnsafeConfiguration):
            settings(**{flag: True})


def test_env_example_parses_to_safe_defaults(tmp_path):
    from app.config import _load_dotenv
    from pathlib import Path
    env = _load_dotenv(Path(__file__).resolve().parent.parent / ".env.example")
    s = Settings.from_env(env)
    assert s.ai_text_model == "gpt-6-luna" and s.ai_vision_model == "gpt-6.1-terra"
    assert not s.ai_configured


def test_openai_adapter_payload_and_parsing_over_http():
    seen = {}

    def handler(request: httpx.Request):
        seen["body"] = json.loads(request.content)
        seen["auth"] = request.headers["authorization"]
        return httpx.Response(200, json={"model": "gpt-6-luna", "status": "completed", "usage": {"input_tokens": 120, "output_tokens": 40},
                                         "output": [{"type": "message", "content": [{"type": "output_text", "text": json.dumps(F1)}]}]})

    p = OpenAIResponsesProvider("sk-test", transport=httpx.MockTransport(handler))
    c = TestClient(create_app(settings(), p, BarcodeService()))
    r = c.post("/v1/parse", json=parse_body(), headers=AUTH)
    assert r.status_code == 200
    assert seen["body"]["store"] is False and seen["auth"] == "Bearer sk-test"
    metrics = c.app.state.metrics.routes["TEXT:gpt-6-luna"]
    assert metrics["calls"] == 1 and metrics["tokens_in"] == 120


@pytest.mark.parametrize("response,status", [
    (httpx.Response(200, json={"status": "incomplete", "output": []}), 502),
    (httpx.Response(200, json={"status": "completed", "output": [{"type": "message", "content": [{"type": "refusal", "refusal": "no"}]}]}), 502),
    (httpx.Response(200, json={"status": "completed", "output": [{"type": "message", "content": [{"type": "output_text", "text": "{not json"}]}]}), 502),
    (httpx.Response(404, json={"error": {"message": "model not found"}}), 503),
    (httpx.Response(500, text="oops"), 502),
])
def test_openai_adapter_http_failures(response, status):
    calls = []

    def handler(request):
        calls.append(1)
        return response

    p = OpenAIResponsesProvider("sk-test", transport=httpx.MockTransport(handler))
    c = TestClient(create_app(settings(), p, BarcodeService()))
    r = c.post("/v1/parse", json=parse_body(), headers=AUTH)
    assert r.status_code == status
    assert "oops" not in r.text and "model not found" not in r.text
    assert len(calls) == 1


def test_openai_adapter_timeout_no_retry():
    calls = []

    def handler(request):
        calls.append(1)
        raise httpx.ReadTimeout("slow")

    p = OpenAIResponsesProvider("sk-test", transport=httpx.MockTransport(handler))
    c = TestClient(create_app(settings(), p, BarcodeService()))
    assert c.post("/v1/parse", json=parse_body(), headers=AUTH).status_code == 504
    assert len(calls) == 1


def test_a11_barcodes():
    assert is_valid_barcode("4006381333931") and is_valid_barcode("036000291452") and is_valid_barcode("0036000291452")
    assert not is_valid_barcode("4006381333932") and not is_valid_barcode("12ab")
    products = {"0036000291452": map_open_food_facts("0036000291452", {"status": 1, "product": {"product_name": "Test", "nutriments": {"energy-kcal_100g": 50, "proteins_100g": 1}}})}
    c = TestClient(create_app(settings(), RecordingProvider(), BarcodeService(lambda code: products.get(code))))
    r = c.get("/v1/barcodes/0036000291452", headers=AUTH)
    assert r.status_code == 200 and r.json()["food"]["barcode"] == "0036000291452"
    assert "carbs_g" not in r.json()["food"]["nutrients"]
    assert c.get("/v1/barcodes/4006381333931", headers=AUTH).status_code == 404
    assert c.get("/v1/barcodes/4006381333932", headers=AUTH).status_code == 400
    c2 = TestClient(create_app(settings(), RecordingProvider(), BarcodeService()))
    assert c2.get("/v1/barcodes/4006381333931", headers=AUTH).status_code == 503
    assert c.get("/v1/barcodes/0036000291452").status_code == 401
