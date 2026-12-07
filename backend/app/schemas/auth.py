from datetime import datetime

from pydantic import BaseModel, Field

from app.models.user import User

# Generous caps so oversized input is rejected before it reaches bcrypt; the real rules
# (and their user-facing messages) are in app/services/auth_service.py.


class RegisterRequest(BaseModel):
    name: str = Field(max_length=200)
    email: str = Field(max_length=320)
    password: str = Field(max_length=256)


class LoginRequest(BaseModel):
    email: str = Field(max_length=320)
    password: str = Field(max_length=256)
    remember: bool = False


class UserOut(BaseModel):
    id: int
    name: str
    email: str
    username: str

    @classmethod
    def from_user(cls, user: User) -> "UserOut":
        return cls(id=user.id, name=user.full_name or user.username, email=user.email, username=user.username)


class SessionOut(BaseModel):
    """Returned by register and login. Send `token` as `Authorization: Bearer <token>`."""
    token: str
    expires_at: datetime
    user: UserOut
