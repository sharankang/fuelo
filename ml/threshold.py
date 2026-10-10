"""Pick the confidence below which a prediction should be shown as unsure.

The scan screen used 0.60, which was a guess. A photo of something the model has
never seen still produces a softmax that sums to one, so an out-of-distribution
image came back at 0.69 and was presented as an identification. The question this
answers is: above what confidence is the model actually usually right?

Run: ml/.venv/bin/python ml/threshold.py
"""

import json
import pathlib

import torch
from torch.utils.data import DataLoader
from torchvision import datasets, transforms
from torchvision.models import mobilenet_v2

ML_DIR = pathlib.Path(__file__).parent
MODEL_DIR = ML_DIR / "model"
VAL_DIR = ML_DIR / "dataset" / "val"
IMAGE_SIZE = 224
MEAN = [0.485, 0.456, 0.406]
STD = [0.229, 0.224, 0.225]

classes = json.loads((MODEL_DIR / "classes.json").read_text())
device = torch.device("mps" if torch.backends.mps.is_available() else "cpu")

model = mobilenet_v2()
model.classifier[1] = torch.nn.Linear(model.last_channel, len(classes))
model.load_state_dict(torch.load(MODEL_DIR / "mobilenetv2_fuelo.pt", map_location=device))
model.eval().to(device)

tf = transforms.Compose([
    transforms.Resize(256),
    transforms.CenterCrop(IMAGE_SIZE),
    transforms.ToTensor(),
    transforms.Normalize(MEAN, STD),
])
loader = DataLoader(datasets.ImageFolder(VAL_DIR, tf), batch_size=64, num_workers=0)

confidences: list[float] = []
correct: list[bool] = []
with torch.no_grad():
    for images, targets in loader:
        probs = torch.softmax(model(images.to(device)), dim=1)
        top, index = probs.max(dim=1)
        confidences += top.cpu().tolist()
        correct += (index.cpu() == targets).tolist()

total = len(confidences)
print(f"validation images: {total}")
print(f"overall top-1:     {sum(correct) / total:.4f}")
print()
print("threshold  kept    accuracy above  sent to unsure")
for t in [0.50, 0.60, 0.70, 0.75, 0.80, 0.85, 0.90, 0.95]:
    above = [c for conf, c in zip(confidences, correct) if conf >= t]
    if not above:
        continue
    acc = sum(above) / len(above)
    print(f"  {t:.2f}     {len(above):4d}   {acc:.4f}          {total - len(above):4d}"
          f" ({(total - len(above)) / total:.1%})")

wrong = sorted(conf for conf, c in zip(confidences, correct) if not c)
if wrong:
    n = len(wrong)
    print()
    print("confidence of the predictions that were WRONG:")
    print(f"  median {wrong[n // 2]:.3f}   75th pct {wrong[int(n * 0.75)]:.3f}"
          f"   90th pct {wrong[int(n * 0.90)]:.3f}   max {wrong[-1]:.3f}")
