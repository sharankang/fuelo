"""Train the Fuelo dish classifier: MobileNetV2 transfer learning.

This is the only machine-learning component in Fuelo. Targets, the recommender
and nutrition-from-ingredients are all deterministic, see docs/architecture.md.

Pipeline, per CLAUDE.md:
  1. Freeze the ImageNet-pretrained MobileNetV2 backbone, train a fresh head.
  2. Unfreeze the last block and fine tune at a low learning rate.
  3. Export weights plus the class order to ml/model/.

Run:
  ml/.venv/bin/python ml/prepare_dataset.py    # once, builds ml/dataset/
  ml/.venv/bin/python ml/train.py

The class order is taken from labels.json, and prepare_dataset.py writes folders
with those exact names, so ImageFolder's sorted order and labels.json agree. That
correspondence is asserted at startup: if it ever breaks, every prediction would
silently map to the wrong recipe.
"""

import argparse
import json
import pathlib
import time

import torch
import torch.nn as nn
from torch.utils.data import DataLoader
from torchvision import datasets, transforms
from torchvision.models import MobileNet_V2_Weights, mobilenet_v2

ML_DIR = pathlib.Path(__file__).parent
DATA_DIR = ML_DIR / "dataset"
MODEL_DIR = ML_DIR / "model"

IMAGE_SIZE = 224          # MobileNetV2's native input size
BATCH_SIZE = 32
HEAD_EPOCHS = 6
FINE_TUNE_EPOCHS = 4
HEAD_LR = 1e-3
FINE_TUNE_LR = 1e-5
DROPOUT = 0.2

# ImageNet statistics, required because the backbone was pretrained on it.
MEAN = [0.485, 0.456, 0.406]
STD = [0.229, 0.224, 0.225]


def device() -> torch.device:
    if torch.backends.mps.is_available():
        return torch.device("mps")
    if torch.cuda.is_available():
        return torch.device("cuda")
    return torch.device("cpu")


def expected_classes() -> list[str]:
    labels = json.loads((ML_DIR / "labels.json").read_text())["labels"]
    return [entry["dataset_class"] for entry in labels]


def build_loaders() -> tuple[DataLoader, DataLoader, list[str]]:
    train_tf = transforms.Compose([
        transforms.RandomResizedCrop(IMAGE_SIZE, scale=(0.7, 1.0)),
        transforms.RandomHorizontalFlip(),
        transforms.ColorJitter(brightness=0.2, contrast=0.2, saturation=0.2),
        transforms.ToTensor(),
        transforms.Normalize(MEAN, STD),
    ])
    # Validation gets no augmentation, so the reported accuracy reflects the
    # model rather than a lucky crop.
    val_tf = transforms.Compose([
        transforms.Resize(int(IMAGE_SIZE * 1.14)),
        transforms.CenterCrop(IMAGE_SIZE),
        transforms.ToTensor(),
        transforms.Normalize(MEAN, STD),
    ])

    train_set = datasets.ImageFolder(DATA_DIR / "train", train_tf)
    val_set = datasets.ImageFolder(DATA_DIR / "val", val_tf)

    wanted = expected_classes()
    if train_set.classes != wanted or val_set.classes != wanted:
        raise SystemExit(
            "Class order does not match labels.json.\n"
            f"  folders : {train_set.classes}\n"
            f"  labels  : {wanted}\n"
            "Every prediction would map to the wrong recipe. Re-run prepare_dataset.py."
        )

    train_loader = DataLoader(
        train_set, batch_size=BATCH_SIZE, shuffle=True, num_workers=4, pin_memory=False
    )
    val_loader = DataLoader(
        val_set, batch_size=BATCH_SIZE, shuffle=False, num_workers=4, pin_memory=False
    )
    return train_loader, val_loader, train_set.classes


def build_model(num_classes: int) -> nn.Module:
    model = mobilenet_v2(weights=MobileNet_V2_Weights.IMAGENET1K_V1)
    for parameter in model.features.parameters():
        parameter.requires_grad = False
    in_features = model.classifier[1].in_features
    model.classifier = nn.Sequential(
        nn.Dropout(DROPOUT), nn.Linear(in_features, num_classes)
    )
    return model


@torch.no_grad()
def evaluate(model: nn.Module, loader: DataLoader, dev: torch.device) -> tuple[float, float]:
    """Return (top-1, top-3) accuracy over the whole loader."""
    model.eval()
    top1 = top3 = total = 0
    for images, targets in loader:
        images, targets = images.to(dev), targets.to(dev)
        logits = model(images)
        _, ranked = logits.topk(3, dim=1)
        correct = ranked.eq(targets.view(-1, 1))
        top1 += correct[:, 0].sum().item()
        top3 += correct.any(dim=1).sum().item()
        total += targets.size(0)
    return top1 / total, top3 / total


def run_epochs(
    model: nn.Module,
    train_loader: DataLoader,
    val_loader: DataLoader,
    dev: torch.device,
    epochs: int,
    optimiser: torch.optim.Optimizer,
    phase: str,
    best: float,
) -> float:
    criterion = nn.CrossEntropyLoss(label_smoothing=0.1)
    for epoch in range(1, epochs + 1):
        model.train()
        started = time.time()
        running = seen = 0
        for images, targets in train_loader:
            images, targets = images.to(dev), targets.to(dev)
            optimiser.zero_grad()
            loss = criterion(model(images), targets)
            loss.backward()
            optimiser.step()
            running += loss.item() * targets.size(0)
            seen += targets.size(0)

        top1, top3 = evaluate(model, val_loader, dev)
        print(
            f"{phase} epoch {epoch}/{epochs}  loss {running / seen:.3f}  "
            f"val top1 {top1 * 100:.2f}%  top3 {top3 * 100:.2f}%  "
            f"({time.time() - started:.0f}s)"
        )
        if top1 > best:
            best = top1
            MODEL_DIR.mkdir(parents=True, exist_ok=True)
            torch.save(model.state_dict(), MODEL_DIR / "mobilenetv2_fuelo.pt")
    return best


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--head-epochs", type=int, default=HEAD_EPOCHS)
    parser.add_argument("--fine-tune-epochs", type=int, default=FINE_TUNE_EPOCHS)
    args = parser.parse_args()

    if not DATA_DIR.exists():
        raise SystemExit(
            f"No dataset at {DATA_DIR}. Run ml/prepare_dataset.py first."
        )

    dev = device()
    train_loader, val_loader, classes = build_loaders()
    print(f"device {dev}, {len(classes)} classes, "
          f"{len(train_loader.dataset)} train, {len(val_loader.dataset)} val")

    model = build_model(len(classes)).to(dev)

    # Stage 1: frozen backbone, train the head only.
    optimiser = torch.optim.AdamW(model.classifier.parameters(), lr=HEAD_LR)
    best = run_epochs(model, train_loader, val_loader, dev,
                      args.head_epochs, optimiser, "head", 0.0)

    # Stage 2: unfreeze the last backbone block and fine tune gently. Going
    # further than this overfits fast on a set this size.
    for parameter in model.features[-4:].parameters():
        parameter.requires_grad = True
    optimiser = torch.optim.AdamW(
        [p for p in model.parameters() if p.requires_grad], lr=FINE_TUNE_LR
    )
    best = run_epochs(model, train_loader, val_loader, dev,
                      args.fine_tune_epochs, optimiser, "finetune", best)

    # Reload the best checkpoint before the final measurement, since the last
    # epoch is not necessarily the best one.
    model.load_state_dict(torch.load(MODEL_DIR / "mobilenetv2_fuelo.pt", map_location=dev))
    top1, top3 = evaluate(model, val_loader, dev)

    metrics = {
        "architecture": "mobilenet_v2",
        "pretrained": "IMAGENET1K_V1",
        "dataset": json.loads((ML_DIR / "labels.json").read_text())["dataset"],
        "classes": classes,
        "train_images": len(train_loader.dataset),
        "val_images": len(val_loader.dataset),
        "image_size": IMAGE_SIZE,
        "head_epochs": args.head_epochs,
        "fine_tune_epochs": args.fine_tune_epochs,
        "val_top1": round(top1, 4),
        "val_top3": round(top3, 4),
    }
    (MODEL_DIR / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n")
    # The class order is exported next to the weights so the service never has to
    # trust that labels.json was left untouched after training.
    (MODEL_DIR / "classes.json").write_text(json.dumps(classes, indent=2) + "\n")

    print(f"\nbest val top1 {top1 * 100:.2f}%  top3 {top3 * 100:.2f}%")
    print(f"weights and metrics written to {MODEL_DIR}")


if __name__ == "__main__":
    main()
