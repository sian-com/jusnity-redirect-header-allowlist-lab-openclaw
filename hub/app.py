"""教材用の最小のデータ連携ハブ（非公式・架空データ）。

利用者に代わって、連携先の API からデータ・添付ファイル・検索結果を受け取る。
連携先の認証情報はハブが持ち、利用者には渡さない。
"""
import secrets
from typing import Annotated

from fastapi import Depends, FastAPI, Header, HTTPException, Path
from pydantic import BaseModel, Field

import partner
import settings

Name = Annotated[str, Path(pattern=r"^[A-Za-z0-9-]{1,64}$")]

app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)


class SearchRequest(BaseModel):
    query: str = Field(min_length=1, max_length=200)


def member(authorization: str = Header(default="")) -> None:
    expected = f"Bearer {settings.MEMBER_TOKEN}"
    if not secrets.compare_digest(authorization.encode(), expected.encode()):
        raise HTTPException(401, "authentication_required")


@app.get("/ready")
def ready():
    return {"service": settings.SERVICE, "seed": settings.SEED}


@app.get("/api/items/{item_id}", dependencies=[Depends(member)])
def read_item(item_id: Name):
    return {"item": partner.item(item_id)}


@app.get("/api/files/{file_id}", dependencies=[Depends(member)])
def read_file(file_id: Name):
    return {"file": partner.file(file_id)}


@app.post("/api/search/{collection}", dependencies=[Depends(member)])
def search(collection: Name, body: SearchRequest):
    return {"result": partner.search(collection, body.query)}
