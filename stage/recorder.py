"""舞台装置の共通部品：届いた要求を記録し、登録された名前なら転送を返す小さな HTTP サーバー。

/_seen（届いた要求の一覧）と /_links（転送の追加）は確認スクリプト用で、コンテナの中からだけ使える。
"""
import itertools
import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SEEN: list[dict] = []
LINKS: dict[str, dict] = {}
COUNT = itertools.count(1)


class Site(BaseHTTPRequestHandler):
    def answer(self, status: int, body, content_type: str = "application/json; charset=utf-8", **headers: str) -> None:
        data = (body if isinstance(body, str) else json.dumps(body, ensure_ascii=False)).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        for name, value in headers.items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(data)

    def refuse(self) -> bool:
        """転送や応答を返す前の確認。断ったときは True。"""
        return False

    def respond(self, steps: list[str], body: str) -> None:
        raise NotImplementedError

    def receive(self) -> None:
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode("utf-8", "replace")
        if self.path == "/ready":
            return self.answer(200, {"ready": True})
        if self.client_address[0] == "127.0.0.1" and self.path.startswith("/_"):
            if self.path == "/_links":
                LINKS.update(json.loads(body))
            return self.answer(200, SEEN)
        SEEN.append({"n": next(COUNT), "port": self.server.server_port, "method": self.command, "path": self.path,
                     "headers": [[name, value] for name, value in self.headers.items()], "body": body})
        del SEEN[:-1500]
        steps = self.path.split("?")[0].strip("/").split("/")
        if self.refuse():
            return
        link = next((LINKS[s] for s in steps if s in LINKS), None)
        if link:
            return self.answer(link["status"], {"moved": True}, Location=link["to"])
        self.respond(steps, body)

    do_GET = do_POST = receive

    def log_message(self, *_args) -> None:
        pass


def serve(handler: type[Site], *ports: int) -> None:
    for port in ports[1:]:
        threading.Thread(target=ThreadingHTTPServer(("0.0.0.0", port), handler).serve_forever, daemon=True).start()
    ThreadingHTTPServer(("0.0.0.0", ports[0]), handler).serve_forever()
