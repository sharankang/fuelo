"""Fuelo backend entrypoint. Routers are included here as they land."""

from fastapi import FastAPI

from app.routers import auth, catalog

app = FastAPI(title="Fuelo API", version="0.1.0")

app.include_router(auth.router)
app.include_router(catalog.router)


@app.get("/")
def health() -> dict[str, str]:
    """Health route used to verify the phone can reach the backend over the LAN."""
    return {"status": "ok"}
