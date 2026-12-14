from __future__ import annotations

from dataclasses import dataclass

MESSAGES = {
    400: "Die Eingabe ist ungültig.",
    401: "Kein gültiger Zugang.",
    404: "Nicht gefunden.",
    413: "Das Bild ist zu groß.",
    415: "Dieses Format wird nicht unterstützt.",
    422: "Der Entwurf ist ungültig.",
    429: "Zu viele Anfragen. Bitte kurz warten.",
    502: "Die Analyse hat keine gültige Antwort geliefert.",
    503: "Die Analyse ist gerade nicht verfügbar.",
    504: "Die Analyse hat zu lange gedauert.",
}

RETRYABLE = {429, 502, 503, 504}


@dataclass
class GatewayError(Exception):
    status: int
    code: str
    message: str | None = None

    def body(self, request_id: str) -> dict:
        return {
            "code": self.code,
            "message": self.message or MESSAGES.get(self.status, "Fehler."),
            "retryable": self.status in RETRYABLE,
            "requestId": request_id,
        }
