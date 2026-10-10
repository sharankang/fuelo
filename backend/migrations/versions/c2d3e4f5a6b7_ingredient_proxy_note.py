"""Record on the ingredient itself when its numbers come from a proxy food.

Ten of the 242 catalog ingredients have no row of their own in USDA SR Legacy,
so they borrow the closest real food: paneer takes whole-milk ricotta, poha
takes plain raw rice, garam masala takes curry powder, and so on. Which food
was borrowed, and why, was recorded only in data/ingredients.csv.

That is fine while someone is reading the repo and useless to anyone holding
the database. NFR-1 is that every nutrition number stays traceable to its
source, and a borrowed number is exactly the case where traceability matters
most, because the figure is honest about a different food than the one named.

Backfilled from data/nutrition_composition.csv, which is the authored source.
Null means the ingredient resolved to its own USDA row, which is the normal case.

Revision ID: c2d3e4f5a6b7
Revises: b1c2d3e4f5a6
"""

import csv
import pathlib

import sqlalchemy as sa
from alembic import op

revision = "c2d3e4f5a6b7"
down_revision = "b1c2d3e4f5a6"
branch_labels = None
depends_on = None

COMPOSITION = (
    pathlib.Path(__file__).resolve().parents[3] / "data" / "nutrition_composition.csv"
)


def upgrade() -> None:
    op.add_column("ingredients", sa.Column("proxy_note", sa.Text(), nullable=True))
    for row in csv.DictReader(COMPOSITION.open()):
        note = (row.get("proxy_note") or "").strip()
        if not note:
            continue
        op.execute(
            sa.text(
                "UPDATE ingredients SET proxy_note = :note WHERE name = :name"
            ).bindparams(note=note, name=row["name"])
        )


def downgrade() -> None:
    op.drop_column("ingredients", "proxy_note")
