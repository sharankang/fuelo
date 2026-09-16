"""Fuelo backend entrypoint. Routers are included here as they land."""

from fastapi import FastAPI, Request, status
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

from app.routers import (
    auth,
    catalog,
    classify,
    meals,
    nutrition,
    pantry,
    profile,
    recommend,
)

app = FastAPI(title="Fuelo API", version="0.1.0")

app.include_router(auth.router)
app.include_router(catalog.router)
app.include_router(classify.router)
app.include_router(meals.router)
app.include_router(nutrition.router)
app.include_router(pantry.router)
app.include_router(profile.router)
app.include_router(recommend.router)


@app.exception_handler(RequestValidationError)
def validation_error_handler(request: Request, exc: RequestValidationError) -> JSONResponse:
    """Return 400 with the offending field named, per the contract in
    specs/02-api.md and the acceptance criteria for FR-3.

    FastAPI's default is a 422 carrying a list of error objects, which is a
    different status and a different body shape from the one the app expects.
    """
    problems = []
    for error in exc.errors():
        # loc looks like ("body", "age"); drop the leading source segment.
        field = ".".join(str(part) for part in error["loc"][1:]) or "request"
        problems.append(f"{field}: {error['msg']}")
    return JSONResponse(
        status_code=status.HTTP_400_BAD_REQUEST,
        content={"detail": "; ".join(problems)},
    )


@app.get("/")
def health() -> dict[str, str]:
    """Health route used to verify the phone can reach the backend over the LAN."""
    return {"status": "ok"}
