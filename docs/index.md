---
type: index
title: Fuelo Knowledge Bundle
description: Entry point to Fuelo's dev-time knowledge base (OKF-style curated Markdown).
tags: [fuelo, index, okf]
updated: 2026-09-16
---

# Fuelo Knowledge Bundle (OKF)

This `docs/` folder is Fuelo's **development-time** knowledge base, authored in an OKF style: curated Markdown with YAML front matter and explicit links. It is NOT shipped in the app; it exists so AI coding tools (and humans) build against grounded, consistent context. The app's runtime data lives in Postgres, not here.

## Concepts
- [Architecture](architecture.md) - components, request flow, how the pieces connect.
- [Data model](data-model.md) - Postgres schema, entities, the tick/cross state rules.
- [Nutrition rules](nutrition-rules.md) - target computation (Mifflin-St Jeor) and data sources.
- [Recommender logic](recommender-logic.md) - the deterministic filter + ranking + gap-filler.
- [ML model](ml-model.md) - the trained dish classifier, its accuracy, and the class-to-recipe mapping.
- [Equipment tagging](equipment-tagging.md) - deriving equipment requirements from recipe steps.
- [Local deployment](deployment.md) - running the whole backend stack with Docker Compose on one machine.
- [Conventions](conventions.md) - coding conventions, config, API base-URL handling.
- [Glossary](glossary.md) - shared terms.

## See also
- `../CLAUDE.md` - agent memory / golden rules.
- `../spec.md` - feature spec (what Fuelo does).
- `../SETUP.md` - build runbook.
