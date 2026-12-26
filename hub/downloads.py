"""添付ファイルを受け取る部品。"""
import httpx
from fastapi import HTTPException

from outbound import MAX_REDIRECTS, TIMEOUT


def fetch(url: str, headers: dict[str, str]) -> httpx.Response:
    try:
        # 欠陥（層3）：転送を HTTP クライアントに任せる。クライアントが別オリジンで外すのは Authorization だけで、独自の認証ヘッダーは残る
        with httpx.Client(trust_env=False, timeout=TIMEOUT, follow_redirects=True, max_redirects=MAX_REDIRECTS) as client:
            return client.get(url, headers=headers)
    except (httpx.HTTPError, httpx.InvalidURL):
        raise HTTPException(502, "partner_unavailable") from None
