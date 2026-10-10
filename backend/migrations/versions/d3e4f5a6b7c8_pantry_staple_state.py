"""Add the "staple" pantry state.

A tick means "I have this right now" and is cleared at the next session
boundary, because an ingredient may have been used up. That is right for
tomatoes and wrong for turmeric. Salt, oil, spices and jars do not get consumed
by one dish, so every session began by re-ticking the thirty things that had not
changed, which is both tedious and a reason to stop bothering, at which point
the recommender quietly loses most of what the user actually owns.

"staple" is a tick that persists. It counts as available everywhere a tick
counts, and the session reset leaves it alone.

Nothing is migrated into it. Existing ticks stay ticks and existing crosses stay
crosses, because which of a user's ticks are really staples is their judgement
and not something to guess at. The column widens, no row changes.

Revision ID: d3e4f5a6b7c8
Revises: c2d3e4f5a6b7
"""

from alembic import op

revision = "d3e4f5a6b7c8"
down_revision = "c2d3e4f5a6b7"
branch_labels = None
depends_on = None

# pantry_state is shared by user_pantry and user_equipment.
ENUM_NAME = "pantry_state"


def upgrade() -> None:
    # ALTER TYPE ... ADD VALUE cannot run inside a transaction block on older
    # Postgres, and on newer versions the new label is not usable until the
    # transaction commits. An autocommit block sidesteps both.
    with op.get_context().autocommit_block():
        op.execute(f"ALTER TYPE {ENUM_NAME} ADD VALUE IF NOT EXISTS 'staple'")


def downgrade() -> None:
    """Postgres cannot drop a value from an enum, so the type is rebuilt.

    Any staple rows become plain ticks rather than being deleted. Losing the
    persistence is unavoidable going backwards; losing the user's statement that
    they have the ingredient at all is not, and would silently shrink what the
    recommender believes they own.
    """
    op.execute(
        "UPDATE user_pantry SET state = 'tick' WHERE state = 'staple'"
    )
    op.execute(
        "UPDATE user_equipment SET state = 'tick' WHERE state = 'staple'"
    )
    op.execute(f"ALTER TYPE {ENUM_NAME} RENAME TO {ENUM_NAME}_old")
    op.execute(f"CREATE TYPE {ENUM_NAME} AS ENUM ('tick', 'cross')")
    for table in ("user_pantry", "user_equipment"):
        op.execute(
            f"ALTER TABLE {table} ALTER COLUMN state TYPE {ENUM_NAME} "
            f"USING state::text::{ENUM_NAME}"
        )
    op.execute(f"DROP TYPE {ENUM_NAME}_old")
