"""Central model router. The endpoint determines the task type; clients never choose models."""
from __future__ import annotations

from dataclasses import dataclass
from enum import Enum

from .config import Settings


class TaskType(str, Enum):
    TEXT = "TEXT"
    PHOTO = "PHOTO"


@dataclass(frozen=True)
class Route:
    task: TaskType
    model: str
    reasoning_effort: str
    timeout_seconds: float


class UnknownTask(ValueError):
    pass


def resolve(task: TaskType | str, settings: Settings) -> Route:
    try:
        task = TaskType(task)
    except ValueError as exc:
        raise UnknownTask(str(task)) from exc
    if task is TaskType.TEXT:
        return Route(task, settings.ai_text_model, settings.ai_text_reasoning_effort, settings.ai_text_timeout_seconds)
    return Route(task, settings.ai_vision_model, settings.ai_vision_reasoning_effort, settings.ai_image_timeout_seconds)
