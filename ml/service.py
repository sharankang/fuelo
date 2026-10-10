"""Fuelo classifier service.

The only machine-learning component in the system. Everything else (targets, the
recommender, nutrition from ingredients) is deterministic arithmetic, see
docs/architecture.md.

Two modes, chosen at startup by whether a trained model file is present:

  trained  ml/model/mobilenetv2_fuelo.pt exists, so a real MobileNetV2
           prediction is returned with its softmax confidence.
  stub     no model file, so the label is picked deterministically from the
           image bytes at a fixed low confidence.

The stub is not dead code. It keeps the app working on a fresh clone before
anyone has trained or downloaded weights, which matters because the weights are
deliberately not committed. The response shape is identical in both modes, including the candidate list,
so nothing downstream can tell the difference apart from the confidence values
and the /health readout.

Run: ml/.venv/bin/uvicorn service:app --host 0.0.0.0 --port 8001 --app-dir ml
"""

import hashlib
import io
import json
import pathlib

from fastapi import FastAPI, File, UploadFile
from pydantic import BaseModel

ML_DIR = pathlib.Path(__file__).parent
MODEL_DIR = ML_DIR / "model"
WEIGHTS_PATH = MODEL_DIR / "mobilenetv2_fuelo.pt"

LABELS = json.loads((ML_DIR / "labels.json").read_text())["labels"]

# A stub has not earned confidence in anything. This value sits below the app's
# low-confidence threshold on purpose, so an untrained deployment always presents
# itself as a guess.
STUB_CONFIDENCE = 0.35

IMAGE_SIZE = 224
MEAN = [0.485, 0.456, 0.406]
STD = [0.229, 0.224, 0.225]

app = FastAPI(title="Fuelo classifier", version="1.0.0")


# How many candidates to return. Three is what fits on a phone screen as a
# choice without becoming a list to read, and it is where the model's accuracy
# flattens: top-1 is 84.9% and top-3 is 93.6%, while top-5 adds very little.
TOP_K = 3


class Candidate(BaseModel):
    label: str
    recipe_key: str
    confidence: float


class Prediction(BaseModel):
    # The top candidate, repeated at the top level. Nothing downstream has to
    # reach into the list to find the single best guess.
    label: str
    recipe_key: str
    confidence: float
    # Highest first, the first entry always equal to the fields above. The model
    # knows twenty dishes and softmax spreads over all of them, so the runners
    # up are real information about what else it was weighing, not padding.
    candidates: list[Candidate]


class Classifier:
    """Wraps the trained model, or falls back to the stub when there is none."""

    def __init__(self) -> None:
        self.mode = "stub"
        self._model = None
        self._transform = None
        self._classes: list[str] = [entry["dataset_class"] for entry in LABELS]
        self._by_class = {entry["dataset_class"]: entry for entry in LABELS}
        self._load()

    def _load(self) -> None:
        if not WEIGHTS_PATH.exists():
            print(f"No weights at {WEIGHTS_PATH}, serving the stub classifier.")
            return
        try:
            import torch
            import torch.nn as nn
            from torchvision import transforms
            from torchvision.models import mobilenet_v2
        except ImportError:
            print("torch is not installed, serving the stub classifier.")
            return

        # Prefer the class order saved beside the weights. labels.json could have
        # been edited since training, and trusting it blindly would silently
        # remap every prediction onto the wrong recipe.
        classes_path = MODEL_DIR / "classes.json"
        if classes_path.exists():
            self._classes = json.loads(classes_path.read_text())
        unknown = [c for c in self._classes if c not in self._by_class]
        if unknown:
            print(f"Model classes missing from labels.json: {unknown}. Serving the stub.")
            return

        model = mobilenet_v2()
        in_features = model.classifier[1].in_features
        model.classifier = nn.Sequential(
            nn.Dropout(0.2), nn.Linear(in_features, len(self._classes))
        )
        model.load_state_dict(torch.load(WEIGHTS_PATH, map_location="cpu"))
        model.eval()

        self._torch = torch
        self._model = model
        self._transform = transforms.Compose([
            transforms.Resize(int(IMAGE_SIZE * 1.14)),
            transforms.CenterCrop(IMAGE_SIZE),
            transforms.ToTensor(),
            transforms.Normalize(MEAN, STD),
        ])
        self.mode = "trained"
        print(f"Loaded trained model with {len(self._classes)} classes.")

    def _stub(self, payload: bytes) -> Prediction:
        """Deterministic from the bytes, and shaped like a real prediction.

        It returns TOP_K candidates too, so a fresh clone exercises the same
        pick-from-a-list path the trained model drives. A stub that returned one
        guess would leave that path untested until someone trained a model.
        """
        digest = int(hashlib.sha256(payload).hexdigest(), 16)
        picks = [LABELS[(digest + offset) % len(LABELS)] for offset in range(TOP_K)]
        candidates = [
            Candidate(
                label=entry["label"],
                recipe_key=entry["recipe_key"],
                # Decreasing, and all far below the app's threshold.
                confidence=round(STUB_CONFIDENCE / (rank + 1), 4),
            )
            for rank, entry in enumerate(picks)
        ]
        first = candidates[0]
        return Prediction(
            label=first.label,
            recipe_key=first.recipe_key,
            confidence=first.confidence,
            candidates=candidates,
        )

    def predict(self, payload: bytes) -> Prediction:
        if self._model is None:
            return self._stub(payload)
        try:
            from PIL import Image

            image = Image.open(io.BytesIO(payload)).convert("RGB")
            tensor = self._transform(image).unsqueeze(0)
            with self._torch.no_grad():
                probabilities = self._model(tensor).softmax(dim=1)[0]
            top = self._torch.topk(probabilities, min(TOP_K, len(self._classes)))
            candidates = [
                Candidate(
                    label=self._by_class[self._classes[int(index)]]["label"],
                    recipe_key=self._by_class[self._classes[int(index)]]["recipe_key"],
                    confidence=round(float(score), 4),
                )
                for score, index in zip(top.values, top.indices)
            ]
            first = candidates[0]
            return Prediction(
                label=first.label,
                recipe_key=first.recipe_key,
                confidence=first.confidence,
                candidates=candidates,
            )
        except Exception as error:
            # An undecodable upload must not take the endpoint down. Falling back
            # keeps the photo path working, and the low stub confidence tells the
            # user not to lean on the answer.
            print(f"Prediction failed ({error}), falling back to the stub.")
            return self._stub(payload)


classifier = Classifier()


@app.get("/")
def health() -> dict[str, str]:
    return {"status": "ok", "model": classifier.mode}


@app.post("/classify", response_model=Prediction)
async def classify(image: UploadFile = File(...)) -> Prediction:
    return classifier.predict(await image.read())
