"""Fuelo backend entrypoint. Routers are included here as they land."""

import logging

from fastapi import FastAPI, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

from app.config import settings
from app.errors import summarise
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

logger = logging.getLogger("fuelo")

app = FastAPI(title="Fuelo API", version="1.0.0")

# CORS exists for the Flutter web build. A browser refuses a cross-origin call
# without it, and the web app is served from a different port than the API.
# Credentials are off because auth travels in the Authorization header, not a
# cookie, so there is nothing for the browser to attach.
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origin_list,
    allow_origin_regex=settings.cors_allow_origin_regex or None,
    allow_credentials=False,
    allow_methods=["GET", "POST", "PUT", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type"],
)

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
    """Return 400 with copy the user can act on, per specs/02-api.md and FR-3.

    Two things are wrong with the default. FastAPI returns 422 with a list of
    error objects, which is neither the status nor the shape the app expects.
    And pydantic's messages are written for developers, so they surface library
    jargon straight into the interface. app/errors.py rewrites both.
    """
    return JSONResponse(
        status_code=status.HTTP_400_BAD_REQUEST,
        content={"detail": summarise(exc.errors())},
    )


@app.exception_handler(Exception)
def unhandled_error_handler(request: Request, exc: Exception) -> JSONResponse:
    """Never let a stack trace or an internal message reach the app.

    The user gets one plain sentence; the detail goes to the server log where it
    belongs.
    """
    logger.exception("Unhandled error on %s %s", request.method, request.url.path)
    return JSONResponse(
        status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
        content={"detail": "Something went wrong on the Fuelo server. Please try again."},
    )


@app.get("/")
def health() -> dict[str, str]:
    """Health route used to verify the phone can reach the backend over the LAN."""
    return {"status": "ok"}
