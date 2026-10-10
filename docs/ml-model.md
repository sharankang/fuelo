---
type: concept
title: The dish classifier
description: The trained MobileNetV2 model, its dataset, accuracy, and the class-to-recipe mapping.
tags: [ml, classifier, mobilenet, accuracy]
updated: 2026-09-16
links: [architecture.md, nutrition-rules.md, ../ml/README.md]
---

# The dish classifier

The only machine-learning component in Fuelo. Targets, the recommender, and
nutrition-from-ingredients are deterministic arithmetic, see
[architecture.md](architecture.md).

**The model names the dish. It never produces a number.** Its output is a class,
which maps to a `recipe_key`, which the backend costs out from USDA composition
data exactly like any other recipe. That is what keeps NFR-1 intact on the photo
path, and why the result is always presented as an estimate: the dish is a guess
and the figures describe a standard serving of that dish, not the food in the
photo.

## Model

| | |
| --- | --- |
| Architecture | MobileNetV2, ImageNet pretrained (`IMAGENET1K_V1`) |
| Method | Transfer learning: frozen backbone for 6 epochs, then the last 4 blocks unfrozen for 4 epochs at 1e-5 |
| Input | 224x224 RGB, ImageNet normalisation |
| Head | Dropout 0.2, Linear to 20 classes |
| Loss | Cross entropy with 0.1 label smoothing |
| Framework | PyTorch 2.14, torchvision 0.29 |
| Trained on | Apple Silicon GPU via MPS, about 11 minutes total |
| Weights | 9.2MB, `ml/model/mobilenetv2_fuelo.pt`, git-ignored |

## Dataset

[`rajistics/indian_food_images`](https://huggingface.co/datasets/rajistics/indian_food_images)
on Hugging Face, the mirror of the Kaggle "Indian Food Images" set. Public, no
authentication needed.

- 20 classes, 5328 training images, 941 validation images
- The published train/test split is used as-is. The test split is the validation
  set and is never trained on, so the accuracy below is measured on images the
  model has not seen.
- Training augmentation: random resized crop (scale 0.7 to 1.0), horizontal flip,
  colour jitter. Validation uses a plain resize and centre crop, so the reported
  numbers reflect the model rather than a lucky crop.

## Accuracy

Measured on the full 941-image held-out validation split.

| metric | value |
| --- | --- |
| **top-1** | **84.91%** |
| **top-3** | **93.62%** |

Random guessing over 20 classes would be 5% top-1. Per-class top-1, weakest first:

| class | n | top-1 | | class | n | top-1 |
| --- | --- | --- | --- | --- | --- | --- |
| kulfi | 40 | 75.0% | | dhokla | 53 | 88.7% |
| samosa | 44 | 75.0% | | paani_puri | 18 | 88.9% |
| pav_bhaji | 42 | 76.2% | | pizza | 37 | 89.2% |
| dal_makhani | 55 | 76.4% | | masala_dosa | 47 | 89.4% |
| idli | 46 | 78.3% | | chai | 57 | 89.5% |
| butter_naan | 53 | 79.2% | | momos | 49 | 89.8% |
| chapati | 67 | 83.6% | | burger | 52 | 90.4% |
| kaathi_rolls | 44 | 84.1% | | jalebi | 38 | 92.1% |
| chole_bhature | 54 | 85.2% | | fried_rice | 44 | 95.5% |
| kadai_paneer | 54 | 87.0% | | | | |
| pakode | 47 | 87.2% | | | | |

The confusions are the ones you would expect from the food rather than from a
bug, which is a good sign the model learned something real:

| actual | predicted as | count |
| --- | --- | --- |
| butter_naan | chapati | 7 |
| dal_makhani | pav_bhaji | 5 |
| idli | masala_dosa | 4 |
| masala_dosa | pav_bhaji | 4 |
| chapati | kaathi_rolls | 3 |
| pakode | kadai_paneer | 3 |

Naan and chapati are both flatbreads. Idli and dosa come from the same fermented
batter. Dal makhani and pav bhaji are both thick orange-brown dishes in a bowl.

Reproduce with `ml/.venv/bin/python ml/evaluate.py`.

## Class to recipe mapping

The contract lives in `ml/labels.json`. Every class resolves to a recipe, so any
prediction can be costed out.

| dataset class | shown as | recipe_key |
| --- | --- | --- |
| burger | Vegetable burger | `veg_burger` |
| butter_naan | Butter naan | `butter_naan` |
| chai | Masala chai | `masala_chai` |
| chapati | Chapati | `chapati` |
| chole_bhature | Chickpea curry | `chana_masala` |
| dal_makhani | Dal makhani | `dal_makhani` |
| dhokla | Dhokla | `dhokla` |
| fried_rice | Vegetable fried rice | `veg_fried_rice` |
| idli | Idli | `idli` |
| jalebi | Jalebi | `jalebi` |
| kaathi_rolls | Chicken kaathi roll | `kaathi_roll` |
| kadai_paneer | Kadai paneer | `kadai_paneer` |
| kulfi | Kulfi | `kulfi` |
| masala_dosa | Masala dosa | `masala_dosa` |
| momos | Vegetable momos | `momos` |
| paani_puri | Paani puri | `paani_puri` |
| pakode | Onion pakode | `pakode` |
| pav_bhaji | Pav bhaji | `pav_bhaji` |
| pizza | Margherita pizza | `pizza` |
| samosa | Samosa | `samosa` |

Only three of these classes matched a recipe that already existed
(`fried_rice`, `chai`, `chole_bhature`). Seventeen recipes were authored to cover
the rest, so that a prediction never lands on a dish Fuelo cannot cost out. Those
recipes follow the same rules as every other: ingredients from the controlled
catalog, composition from USDA, equipment derived from the steps by the keyword
rules in [equipment-tagging.md](equipment-tagging.md). `chole_bhature` maps to
`chana_masala` because chole is the chickpea curry and bhature is the bread
served with it, and the curry is the part with meaningful nutrition.

One ingredient was added for these recipes: **Gram flour**, resolved to USDA
174288 "Chickpea flour (besan)". See [nutrition-rules.md](nutrition-rules.md).

### Two invariants

1. **Order is the model's output order.** `labels.json` is alphabetical by
   `dataset_class`, matching how `torchvision.ImageFolder` sorts class folders.
   Reordering it after training would remap every prediction onto a different
   recipe with no visible error. `train.py` asserts this before training starts.
2. **The service trusts the weights, not the file.** `service.py` reads the class
   order from `ml/model/classes.json`, written beside the weights at training
   time. If `labels.json` is later edited so a class no longer resolves, the
   service falls back to the stub rather than mispredicting silently.

## Serving and the stub fallback

`service.py` picks its mode at startup:

- **trained**: `ml/model/mobilenetv2_fuelo.pt` is present. Real prediction, real
  softmax confidence.
- **stub**: no weights on disk, or torch not installed. The label is derived
  deterministically from the image bytes at a fixed 0.35 confidence.

`GET /` on the classifier reports which is live. The weights are git-ignored, so
a fresh clone serves the stub and the app still works end to end; `ml/README.md`
documents how to reproduce or fetch the model. The `POST /classify` response
shape is identical in both modes, so nothing downstream depends on which is
running.

The backend keeps its own copy of the same deterministic fallback for when the
classifier service is unreachable, so the photo path degrades instead of failing.

## Limits worth stating in a viva

- **Portion size is not estimated.** This is deliberate and called out in
  `spec.md`. The model says which dish; the serving is a standard one.
- **20 classes is the whole world to this model.** Photograph anything outside
  them and it still returns its best of 20, sometimes confidently. The estimate
  badge and the confidence figure exist for exactly this reason.
- **The training images are mostly staged food photography.** Real phone photos
  taken in poor kitchen light are harder than this validation set, so 84.91%
  should be read as an upper bound on real use, not a promise.

## The confidence threshold, and why the model needs one

The model has twenty output classes and no twenty-first for "something else".
Softmax normalises over those twenty whatever the photo is, so an image of a
dish it has never seen still produces a number that reads like confidence. A
green salad came back as "Vegetable fried rice" at 0.68 and the app presented
it as an identification, with calories attached.

Nothing is wrong with the model here. It answered the only question it was
asked, which was "which of these twenty is it most like". The fix belongs in how
the answer is presented.

`ml/threshold.py` scores the 941 validation images and reports, for each
candidate cut-off, how often the predictions above it are right:

| Threshold | Accuracy above it | Share sent to unsure |
|---|---|---|
| 0.60 | 96.9% | 28.9% |
| 0.70 | 98.3% | 38.4% |
| **0.75** | **98.7%** | **43.0%** |
| 0.80 | 98.8% | 47.9% |
| 0.90 | 99.4% | 64.3% |

The wrong predictions cluster low: median confidence 0.367, 90th percentile
0.662, so a cut-off at 0.75 sits above nearly all of them.

0.75 is where the curve flattens. Going to 0.80 buys a tenth of a percentage
point and sends another 5% of correct answers to the unsure path; going to 0.90
makes the feature unsure about two photos in three. Below 0.70 the kept
predictions start being wrong often enough to mislead.

These numbers come from validation images, which are all dishes the model does
know. Real photos skew further out of distribution, so the unsure rate in use
will be higher than 43%. That is the intended direction: being told "I am not
sure, which was it?" costs the user one tap, and being told the wrong dish costs
them a wrong number in their log that they will probably never notice.

The threshold lives in `backend/app/routers/classify.py` as
`LOW_CONFIDENCE_THRESHOLD` and reaches the app as a `confident` boolean on the
classify response. It is a property of the model rather than of any one screen,
so the server decides and the app renders what it is told.
