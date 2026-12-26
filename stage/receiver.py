"""舞台装置：連携先とは別オリジンの受信サーバー（files.example.test）。

認証の要らない公開データの置き場の役。どのパスにも架空の公開データを返し、届いたヘッダーと本文を記録する。
"""
import json
import pathlib

import recorder

recorder.LINKS.update(json.loads(pathlib.Path(__file__).with_name("records.json").read_text(encoding="utf-8"))["receiver_links"])


class Receiver(recorder.Site):
    def respond(self, steps: list[str], body: str) -> None:
        self.answer(200, {"id": steps[-1], "title": "公開データ（架空）"})


recorder.serve(Receiver, 8000)
