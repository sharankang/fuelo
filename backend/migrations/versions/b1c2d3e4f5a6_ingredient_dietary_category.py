"""Give ingredients a dietary category.

Recipes already carried one, so the recommender could keep a non-vegetarian dish
away from a vegetarian. Ingredients did not, which meant the pantry happily
offered that same user chicken breast to tick (FR-4).

Backfilled from data/ingredients.csv by name. The server default of 'vegan' is
only a floor for rows the backfill does not name, and is the safe direction:
offering a vegan something they can eat is a smaller failure than offering a
vegetarian lamb.

Revision ID: b1c2d3e4f5a6
Revises: 2460390769a7
"""

import sqlalchemy as sa
from alembic import op

revision = "b1c2d3e4f5a6"
down_revision = "2460390769a7"
branch_labels = None
depends_on = None

# Everything not named here is plant only. Kept in step with
# data/ingredients.csv, which is the authored source.
NOT_VEGAN = {
    "veg": [
        "Milk", "Yogurt", "Paneer", "Cheddar cheese", "Butter", "Ghee",
        "Cream", "Mozzarella cheese", "Honey",
    ],
    "egg": ["Egg", "Mayonnaise"],
    "non_veg": ["Chicken breast", "Fish fillet", "Lamb", "Prawns"],
}


def upgrade() -> None:
    # The enum type already exists, created with recipes.dietary_category, so
    # reference it rather than creating it again.
    dietary = sa.Enum(
        "vegan", "veg", "egg", "non_veg", name="dietary_category", create_type=False
    )
    op.add_column(
        "ingredients",
        sa.Column(
            "dietary_category",
            dietary,
            nullable=False,
            server_default="vegan",
        ),
    )
    for category, names in NOT_VEGAN.items():
        op.execute(
            sa.text(
                "UPDATE ingredients SET dietary_category = :category "
                "WHERE name IN :names"
            ).bindparams(
                sa.bindparam("category", value=category, type_=dietary),
                sa.bindparam("names", value=tuple(names), expanding=True),
            )
        )
    # The default has done its job. Leaving it would let a future insert skip
    # the decision silently.
    op.alter_column("ingredients", "dietary_category", server_default=None)


def downgrade() -> None:
    op.drop_column("ingredients", "dietary_category")
