"""Turn the downloaded parquet shards into an ImageFolder tree.

Input:  ml/dataset_raw/{train,test}.parquet   (downloaded, git-ignored)
Output: ml/dataset/{train,val}/<dataset_class>/*.jpg

The published split is 5328 train / 941 test. The test shard is used as the
validation set and is never trained on, so the accuracy reported in
docs/ml-model.md is measured on images the model has not seen.

Only the classes listed in labels.json are written out, and the folder names are
exactly the dataset_class values there. torchvision's ImageFolder sorts class
folders alphabetically, and labels.json is kept in that same order, so a
predicted index maps straight onto a recipe_key without a lookup table.
"""

import io
import json
import pathlib

import pyarrow.parquet as pq
from PIL import Image

ML_DIR = pathlib.Path(__file__).parent
RAW = ML_DIR / "dataset_raw"
OUT = ML_DIR / "dataset"

# Images are resized on the way in so the training loop is not bottlenecked on
# decoding multi-megapixel JPEGs every epoch.
STORE_SIZE = 320


def class_names() -> list[str]:
    labels = json.loads((ML_DIR / "labels.json").read_text())["labels"]
    return [entry["dataset_class"] for entry in labels]


def extract(parquet_path: pathlib.Path, split: str, names: list[str]) -> dict[str, int]:
    table = pq.read_table(parquet_path)
    images = table.column("image").to_pylist()
    labels = table.column("label").to_pylist()

    counts: dict[str, int] = {}
    for index, (record, label_index) in enumerate(zip(images, labels)):
        name = names[label_index]
        target_dir = OUT / split / name
        target_dir.mkdir(parents=True, exist_ok=True)
        try:
            image = Image.open(io.BytesIO(record["bytes"])).convert("RGB")
        except Exception:
            # A handful of rows in this dataset are truncated. Skipping them is
            # better than aborting the whole extraction.
            continue
        image.thumbnail((STORE_SIZE, STORE_SIZE))
        image.save(target_dir / f"{index:06d}.jpg", "JPEG", quality=90)
        counts[name] = counts.get(name, 0) + 1
    return counts


def main() -> None:
    names = class_names()
    print(f"{len(names)} classes from labels.json")

    train_counts = extract(RAW / "train.parquet", "train", names)
    val_counts = extract(RAW / "test.parquet", "val", names)

    print(f"\n{'class':16}{'train':>8}{'val':>6}")
    for name in names:
        print(f"{name:16}{train_counts.get(name, 0):8}{val_counts.get(name, 0):6}")
    print(f"\ntotal train {sum(train_counts.values())}, val {sum(val_counts.values())}")


if __name__ == "__main__":
    main()
