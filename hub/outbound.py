"""連携先へ要求を送る部品。リダイレクトは自前で追いかける。"""
import httpx
from fastapi import HTTPException

TIMEOUT = 5
MAX_REDIRECTS = 3
REDIRECTS = {301, 302, 303, 307, 308}

# 欠陥（層1）：外すヘッダーを名前で並べた拒否リスト。ここに無い名前の認証情報は、別オリジンへも渡る
SENSITIVE_HEADERS = {"authorization", "proxy-authorization", "cookie", "cookie2"}


def headers_for(target: httpx.URL, first: httpx.URL, headers: dict[str, str]) -> dict[str, str]:
    # 欠陥（層2）：ホスト名だけを、最初の URL と比べる。ポートの違いを見ず、元のホストへ戻ると認証情報を付け直す
    if target.host == first.host:
        return dict(headers)
    return {name: value for name, value in headers.items() if name.lower() not in SENSITIVE_HEADERS}


def send(method: str, url: str, headers: dict[str, str], body: dict | None = None) -> httpx.Response:
    first = httpx.URL(url)
    current, carried = first, dict(headers)
    try:
        with httpx.Client(trust_env=False, timeout=TIMEOUT, follow_redirects=False) as client:
            for _ in range(MAX_REDIRECTS + 1):
                res = client.request(method, current, headers=carried, json=body)
                location = res.headers.get("location")
                if res.status_code not in REDIRECTS or not location:
                    return res
                current = current.join(location)
                if res.status_code in (301, 302, 303) and method != "GET":
                    method, body = "GET", None
                # 欠陥（層4）：307・308 では、行き先が別オリジンでも本文をそのまま送り直す
                carried = headers_for(current, first, headers)
    except (httpx.HTTPError, httpx.InvalidURL):
        raise HTTPException(502, "partner_unavailable") from None
    raise HTTPException(502, "too_many_redirects")
