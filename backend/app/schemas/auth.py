"""Request and response models for signup and login."""

from pydantic import BaseModel, ConfigDict, EmailStr, Field

from app.security import MAX_PASSWORD_BYTES


class Credentials(BaseModel):
    email: EmailStr
    password: str = Field(min_length=8, max_length=MAX_PASSWORD_BYTES)


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    email: str


class AuthResponse(BaseModel):
    token: str
    user: UserOut
