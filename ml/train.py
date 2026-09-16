"""Training scaffold for the real Fuelo dish classifier.

NOT TRAINED YET. This file lays out the intended pipeline so the work is
specified, not started. Per specs/00-overview.md a trained CNN is explicitly out
of scope for the MVP, and specs/05-build-plan.md T3.2 asks for a documented
scaffold rather than a model.

Plan, per CLAUDE.md:
  Transfer learning from MobileNetV2 pretrained on ImageNet.
  1. Collect images per label in ml/dataset/<recipe_key>/*.jpg. Food-101 covers
     some Western dishes; the Indian labels need their own collection.
  2. Freeze the MobileNetV2 base, replace the head with GlobalAveragePooling ->
     Dropout -> Dense(len(labels), softmax).
  3. Train the head, then unfreeze the last block and fine tune at a low
     learning rate.
  4. Export to TFLite or a SavedModel and load it in service.py, replacing the
     hash-based stub. The response shape does not change.

TODO before this can run:
  - Choose and install the training stack (tensorflow or torch). It is
    deliberately NOT in ml/.venv yet, because nothing in the MVP needs it and it
    is a large dependency.
  - Assemble the dataset. This is the real cost, not the code below.
  - Decide the train/validation split and the target accuracy that would justify
    replacing the stub.

The label set is the contract between this model and the recipe table: the model
must emit exactly the labels in labels.json, in that order, because service.py
maps the predicted index straight onto a recipe_key.
"""

import json
import pathlib

LABELS_PATH = pathlib.Path(__file__).parent / "labels.json"
DATASET_DIR = pathlib.Path(__file__).parent / "dataset"

IMAGE_SIZE = (224, 224)  # MobileNetV2's native input size
BATCH_SIZE = 32
HEAD_EPOCHS = 10
FINE_TUNE_EPOCHS = 5
FINE_TUNE_LEARNING_RATE = 1e-5


def load_labels() -> list[dict[str, str]]:
    return json.loads(LABELS_PATH.read_text())["labels"]


def main() -> None:
    labels = load_labels()
    print(f"{len(labels)} labels defined in {LABELS_PATH.name}:")
    for index, entry in enumerate(labels):
        print(f"  {index:2}  {entry['label']:30} -> {entry['recipe_key']}")
    if not DATASET_DIR.exists():
        print(f"\nNo dataset at {DATASET_DIR}. Training cannot start.")
        print("This scaffold is intentionally not runnable yet, see the module docstring.")
        return
    raise NotImplementedError(
        "Training is not implemented. Install a training stack and build out the "
        "steps in the module docstring first."
    )


if __name__ == "__main__":
    main()
