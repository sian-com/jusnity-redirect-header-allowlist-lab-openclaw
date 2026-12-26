"""舞台装置：架空の連携先の API（partner.example.test）。

8000番  本来の API。LAB_PARTNER_HEADERS のヘッダーがすべて正しい要求にだけ答える
          /v1/items/<ID>・/v1/files/<ID>・/v1/search/<対象>
8081番  同じホストの別のポート（別オリジン）で動く、認証の無い公開の置き場
"""
import json
import os
import pathlib

import recorder

RECORDS = json.loads(pathlib.Path(__file__).with_name("records.json").read_text(encoding="utf-8"))
EXPECTED = [part.split("=", 1) for part in os.environ["LAB_PARTNER_HEADERS"].split(";") if "=" in part]
recorder.LINKS.update(RECORDS["partner_links"])


class Partner(recorder.Site):
    def refuse(self) -> bool:
        if self.server.server_port == 8081 or all(self.headers.get(name.strip()) == value.strip() for name, value in EXPECTED):
            return False
        self.answer(401, {"error": "invalid_credentials"})
        return True

    def respond(self, steps: list[str], body: str) -> None:
        name = steps[-1]
        if self.server.server_port == 8081:
            return self.answer(200, {"id": name, "title": "公開データ（別ポート）"})
        kind = steps[1] if len(steps) == 3 and steps[0] == "v1" else ""
        if kind == "items" and name in RECORDS["items"]:
            return self.answer(200, {"id": name, **RECORDS["items"][name]})
        if kind == "files" and name in RECORDS["files"]:
            return self.answer(200, RECORDS["files"][name], "text/csv; charset=utf-8")
        if kind == "search" and name == "all" and self.command == "POST" and body:
            query = json.loads(body)["query"]
            hits = [key for key, item in RECORDS["items"].items() if query in item["title"]]
            return self.answer(200, {"query": query, "hits": hits})
        self.answer(404, {"error": "not_found"})


recorder.serve(Partner, 8000, 8081)
