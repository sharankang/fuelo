"""Test fixtures.

The suite runs against its own database (fuelo_test by default) so it never
touches the development data. The database is migrated and seeded once per
session, because the seed is the same committed data the app ships with and the
acceptance scenarios are written against it.
"""

import os
import subprocess
import uuid
from pathlib import Path

import pytest

BACKEND_DIR = Path(__file__).resolve().parents[1]
TEST_DB_URL = os.environ.get(
    "FUELO_TEST_DATABASE_URL",
    f"postgresql+psycopg2://{os.environ.get('USER', 'postgres')}@localhost:5432/fuelo_test",
)

# Must be set before app.config is imported, since settings are read at import time.
os.environ["DATABASE_URL"] = TEST_DB_URL


@pytest.fixture(scope="session", autouse=True)
def database() -> None:
    """Migrate and seed the test database once for the whole session."""
    env = {**os.environ, "DATABASE_URL": TEST_DB_URL}
    venv_bin = BACKEND_DIR / ".venv" / "bin"
    subprocess.run(
        [str(venv_bin / "alembic"), "upgrade", "head"], cwd=BACKEND_DIR, env=env, check=True
    )
    subprocess.run(
        [str(venv_bin / "python"), "-m", "app.seed"], cwd=BACKEND_DIR, env=env, check=True
    )


@pytest.fixture()
def client():
    from fastapi.testclient import TestClient

    from app.main import app

    return TestClient(app)


@pytest.fixture()
def auth(client):
    """A fresh registered user, returning (headers, email)."""
    email = f"{uuid.uuid4().hex[:10]}@example.com"
    response = client.post("/auth/signup", json={"email": email, "password": "secret123"})
    assert response.status_code == 201
    return {"Authorization": f"Bearer {response.json()['token']}"}, email


@pytest.fixture()
def catalog(client):
    ingredients = {i["name"]: i["id"] for i in client.get("/catalog/ingredients").json()}
    equipment = {e["name"]: e["id"] for e in client.get("/catalog/equipment").json()}
    return ingredients, equipment
