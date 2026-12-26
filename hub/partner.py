"""連携先の API の呼び出し。どの要求にも、運用者が設定した認証情報のヘッダーを付ける。"""
import httpx
from fastapi import HTTPException

import downloads
import outbound
import settings


def headers() -> dict[str, str]:
    return {**settings.COMMON_HEADERS, **settings.PARTNER_HEADERS}


def item(item_id: str) -> dict:
    return decode(outbound.send("GET", f"{settings.PARTNER_URL}/v1/items/{item_id}", headers()))


def search(collection: str, query: str) -> dict:
    return decode(outbound.send("POST", f"{settings.PARTNER_URL}/v1/search/{collection}", headers(), {"query": query}))


def file(file_id: str) -> dict:
    res = checked(downloads.fetch(f"{settings.PARTNER_URL}/v1/files/{file_id}", headers()))
    return {"id": file_id, "content_type": res.headers.get("content-type", ""), "text": res.text}


def checked(res: httpx.Response) -> httpx.Response:
    if res.status_code == 404:
        raise HTTPException(404, "not_found")
    if res.status_code != 200:
        raise HTTPException(502, "unexpected_partner_response")
    return res


def decode(res: httpx.Response) -> dict:
    try:
        body = checked(res).json()
    except ValueError:
        body = None
    if not isinstance(body, dict):
        raise HTTPException(502, "unexpected_partner_response")
    return body
