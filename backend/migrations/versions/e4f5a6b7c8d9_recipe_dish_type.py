"""Give every recipe a course.

The Recommend screen returned one flat ranked list, so a masala chai, a chapati
and a chicken curry sat next to each other with nothing to say they answer
different questions. At 111 recipes and 108 feasible for a stocked pantry, that
list is unreadable: someone looking for something to cook tonight has to scan
past the drinks and the side dishes to find it.

dish_type is authored per recipe in data/recipes.json, not inferred. No rule
over names or ingredients gets "Mixed fruit salad" to dessert or "jacket potato"
to side, and guessing wrong is worse than not grouping at all.

The column is NOT NULL with no server default, deliberately. A default would let
an untyped recipe through and surface as a dish filed under the wrong course,
which is the failure this is meant to prevent. The backfill below names every
one of the 111, and the seed raises if data/recipes.json ever omits one.

Revision ID: e4f5a6b7c8d9
Revises: d3e4f5a6b7c8
"""

import json
import pathlib

import sqlalchemy as sa
from alembic import op

revision = "e4f5a6b7c8d9"
down_revision = "d3e4f5a6b7c8"
branch_labels = None
depends_on = None

RECIPES = pathlib.Path(__file__).resolve().parents[3] / "data" / "recipes.json"

DISH_TYPE = sa.Enum(
    "main_course",
    "breakfast",
    "salad",
    "soup",
    "snack",
    "side",
    "dessert",
    "beverage",
    name="dish_type",
)


def upgrade() -> None:
    bind = op.get_bind()
    DISH_TYPE.create(bind, checkfirst=True)
    # Added nullable so existing rows can be backfilled, then tightened. A
    # server default is deliberately never set: see the module docstring.
    op.add_column("recipes", sa.Column("dish_type", DISH_TYPE, nullable=True))

    for entry in json.loads(RECIPES.read_text()):
        op.execute(
            sa.text(
                "UPDATE recipes SET dish_type = :dish_type WHERE key = :key"
            ).bindparams(
                sa.bindparam("dish_type", value=entry["dish_type"], type_=DISH_TYPE),
                sa.bindparam("key", value=entry["key"]),
            )
        )

    # Any row the backfill missed is a recipe not in data/recipes.json, which
    # means the database and the committed data have diverged. Fail loudly here
    # rather than leaving a null the ORM will refuse to load later.
    remaining = bind.execute(
        sa.text("SELECT count(*) FROM recipes WHERE dish_type IS NULL")
    ).scalar_one()
    if remaining:
        raise RuntimeError(
            f"{remaining} recipes are not in data/recipes.json and have no dish_type"
        )

    op.alter_column("recipes", "dish_type", nullable=False)


def downgrade() -> None:
    op.drop_column("recipes", "dish_type")
    DISH_TYPE.drop(op.get_bind(), checkfirst=True)
