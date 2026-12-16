from typing import Annotated, Literal

from pydantic import BaseModel, Field, StringConstraints

# FCM topic names: [a-zA-Z0-9-_.~%]+
Topic = Annotated[str, StringConstraints(min_length=1, max_length=128, pattern=r"^[a-zA-Z0-9\-_.~%]+$")]
FcmToken = Annotated[str, StringConstraints(min_length=1, max_length=512)]


class RegisterToken(BaseModel):
    token: FcmToken
    platform: Literal["android", "ios"]
    topics: list[Topic] = Field(default_factory=list, max_length=50)


class UnregisterToken(BaseModel):
    token: FcmToken


class SendNotification(BaseModel):
    topic: Topic
    title: str = Field(min_length=1, max_length=200)
    body: str = Field(min_length=1, max_length=1000)
    data: dict[str, str] = Field(default_factory=dict)
