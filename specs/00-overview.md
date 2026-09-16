---
type: spec
title: Overview and Scope
description: What the Fuelo MVP includes, excludes, and how to read these specs.
tags: [spec, overview, scope]
updated: 2026-09-16
---

# 00 - Overview and Scope

Fuelo computes a user's daily calorie and macro targets, recommends dishes they can actually cook from what they have (respecting allergies, diet, and available appliances), estimates nutrition from ingredients or a food photo, lets them save meals, and charts their nutrition progress.

## How to read these specs
- `specs/` is the IMPLEMENTATION CONTRACT. Build to it, and verify against the acceptance criteria.
- `docs/` is the conceptual rationale (architecture, formulas, algorithm design). Specs reference it; they do not repeat formulas.
- Order: 00 overview, 01 requirements, 02 API, 03 screens, 04 acceptance, 05 build plan.
- Style rule (from CLAUDE.md): no em dashes anywhere, including UI copy.

## In scope for the MVP
- Email/password auth.
- Profile capture and daily target computation (Mifflin-St Jeor, per docs/nutrition-rules.md).
- Pantry: tick/cross ingredients and equipment from controlled lists, with the persistence rules (cross persists, tick clears).
- Deterministic recommender: feasibility filter, ranking, gap-filler (per docs/recommender-logic.md).
- Nutrition estimation from a dish's ingredients (lookup and aggregate).
- Photo nutrition path with a STUB classifier: capture or upload an image, receive a dish label plus a per-serving nutrition estimate.
- Save meals: "My Meals" (own recipes with steps) and "Saved Recommendations", as separate collections.
- Meal logging and weekly/monthly progress statistics.
- Android build only, tested on a physical phone.

## Out of scope for the MVP (explicit non-goals)
- A trained CNN. The classify endpoint is a stub returning a plausible label; the real model is a later task. Training scaffold lives in `ml/` with a TODO.
- iOS/Xcode build (deferred to the end).
- Cloud deployment (AWS/Docker) - local only for the MVP.
- Any conversational assistant, LLM, RAG, or vector search.
- ML-based personalization of recommendations (cold-start; no data yet).

## Definition of "MVP done"
Every functional requirement in `01-requirements.md` passes its acceptance criteria, and the end-to-end scenarios in `04-acceptance.md` run on a physical Android phone against the local backend.
