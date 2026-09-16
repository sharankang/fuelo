"""Per-class accuracy for the trained classifier.

Reports the same top-1 and top-3 figures train.py records, plus a per-class
breakdown, which is what shows where the model is actually weak rather than
hiding it behind one headline number.

Run: ml/.venv/bin/python ml/evaluate.py
"""

import json
import pathlib

import torch
import torch.nn as nn
from torch.utils.data import DataLoader
from torchvision import datasets, transforms
from torchvision.models import mobilenet_v2

ML_DIR = pathlib.Path(__file__).parent
MODEL_DIR = ML_DIR / "model"
VAL_DIR = ML_DIR / "dataset" / "val"

IMAGE_SIZE = 224
MEAN = [0.485, 0.456, 0.406]
STD = [0.229, 0.224, 0.225]


def main() -> None:
    weights = MODEL_DIR / "mobilenetv2_fuelo.pt"
    if not weights.exists():
        raise SystemExit(f"No weights at {weights}. Run ml/train.py first.")

    classes = json.loads((MODEL_DIR / "classes.json").read_text())
    transform = transforms.Compose([
        transforms.Resize(int(IMAGE_SIZE * 1.14)),
        transforms.CenterCrop(IMAGE_SIZE),
        transforms.ToTensor(),
        transforms.Normalize(MEAN, STD),
    ])
    dataset = datasets.ImageFolder(VAL_DIR, transform)
    if dataset.classes != classes:
        raise SystemExit("Validation folders do not match the model's class order.")
    loader = DataLoader(dataset, batch_size=32, shuffle=False, num_workers=4)

    model = mobilenet_v2()
    in_features = model.classifier[1].in_features
    model.classifier = nn.Sequential(nn.Dropout(0.2), nn.Linear(in_features, len(classes)))
    model.load_state_dict(torch.load(weights, map_location="cpu"))
    model.eval()

    correct = [0] * len(classes)
    seen = [0] * len(classes)
    confused: dict[tuple[int, int], int] = {}
    top1 = top3 = total = 0

    with torch.no_grad():
        for images, targets in loader:
            logits = model(images)
            _, ranked = logits.topk(3, dim=1)
            hits = ranked.eq(targets.view(-1, 1))
            top1 += hits[:, 0].sum().item()
            top3 += hits.any(dim=1).sum().item()
            total += targets.size(0)
            for target, prediction in zip(targets.tolist(), ranked[:, 0].tolist()):
                seen[target] += 1
                if target == prediction:
                    correct[target] += 1
                else:
                    confused[(target, prediction)] = confused.get((target, prediction), 0) + 1

    print(f"validation images: {total}")
    print(f"top-1 {top1 / total * 100:.2f}%   top-3 {top3 / total * 100:.2f}%\n")
    print("%-16s%7s%8s" % ("class", "n", "top-1"))
    order = sorted(range(len(classes)), key=lambda i: correct[i] / max(seen[i], 1))
    for i in order:
        print("%-16s%7d%7.1f%%" % (classes[i], seen[i], correct[i] / max(seen[i], 1) * 100))

    print("\nmost common confusions:")
    for (truth, pred), count in sorted(confused.items(), key=lambda kv: -kv[1])[:8]:
        print(f"  {classes[truth]:16} taken for {classes[pred]:16} {count:3}x")


if __name__ == "__main__":
    main()
