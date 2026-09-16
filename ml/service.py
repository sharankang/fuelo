"""Fuelo classifier service.

This is the ONLY machine-learning component in the system. Everything else
(targets, the recommender, nutrition from ingredients) is deterministic
arithmetic, see docs/architecture.md.

Right now it is a STUB. It does not look at image content; it hashes the bytes
and picks a label deterministically, so the same image always yields the same
answer and the app can be built and demoed end to end before a model exists.
The response shape is final, so swapping in the trained model later changes this
file only. See train.py for the training scaffold.

Run with: ml/.venv/bin/uvicorn service:app --host 0.0.0.0 --port 8001
"""

import hashlib
import json
import pathlib

from fastapi import FastAPI, File, UploadFile
from pydantic import BaseModel

LABELS = json.loads((pathlib.Path(__file__).parent / "labels.json").read_text())["labels"]

# A stub cannot have earned confidence in anything. This value is deliberately
# low so the app shows its low-confidence note, which is the honest presentation
# until a trained model replaces this.
STUB_CONFIDENCE = 0.35

app = FastAPI(title="Fuelo classifier", version="0.1.0")


class Prediction(BaseModel):
    label: str
    recipe_key: str
    confidence: float


@app.get("/")
def health() -> dict[str, str]:
    return {"status": "ok", "model": "stub"}


@app.post("/classify", response_model=Prediction)
async def classify(image: UploadFile = File(...)) -> Prediction:
    payload = await image.read()
    # Deterministic pick: same bytes in, same label out. Not a real prediction.
    index = int(hashlib.sha256(payload).hexdigest(), 16) % len(LABELS)
    chosen = LABELS[index]
    return Prediction(
        label=chosen["label"],
        recipe_key=chosen["recipe_key"],
        confidence=STUB_CONFIDENCE,
    )
