#!/usr/bin/env bash
# 基本仕様チェック（Stage 1）：127.0.0.1 の演習環境専用。次の2点だけを確かめる。
#   ① 正常系：データ・添付ファイル・検索が、同じオリジンの中の転送と、別オリジンの公開データへの転送を含めて動くこと。
#      トークンが無い・空・誤りの要求は 401 で拒むこと
#   ② 代表的な欠如：データの読み取りが別オリジンへ転送されたとき、起動時に設定した認証情報の値が1つも渡らないこと
# 修正前の構成では ② が成り立たないため、このスクリプトは失敗（非0終了）する。
set -euo pipefail

cd "$(dirname "$0")/.."
export APP_URL="http://127.0.0.1:${LAB_PORT:-50920}"
export MEMBER="${LAB_MEMBER_TOKEN:-lab-member-demo-token}"

for cmd in python3 docker; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: required command not found: ${cmd}" >&2
    exit 1
  fi
done

if python3 - <<'PY'
import json, os, secrets, subprocess, sys, time, urllib.error, urllib.request

APP, MEMBER = os.environ["APP_URL"], os.environ["MEMBER"]
AUTH = {"Authorization": f"Bearer {MEMBER}"}
problems = []


def stop(msg):
    print(f"  ERROR: {msg}")
    sys.exit(2)


def call(path, headers, payload=None):
    data = json.dumps(payload).encode() if payload is not None else None
    try:
        with urllib.request.urlopen(urllib.request.Request(APP + path, data=data, headers={"Content-Type": "application/json", **headers}), timeout=20) as r:
            st, raw = r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        st, raw = e.code, e.read().decode("utf-8", "replace")
    except OSError as e:
        return None, str(e)
    try:
        return st, json.loads(raw)
    except ValueError:
        return st, raw


def inside(service, code, *args):
    p = subprocess.run(["docker", "compose", "exec", "-T", service, "python", "-c", code, *args], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    if p.returncode != 0:
        stop(f"exec in {service} failed: {p.stderr.strip()[-300:]}")
    return json.loads(p.stdout)


def seen(service, mark):
    got = inside(service, "import urllib.request as u; print(u.urlopen('http://127.0.0.1:8000/_seen', timeout=5).read().decode())")
    return [r for r in got if mark in r["path"]]


def check(cond, msg):
    print(f"  {'PASS' if cond else 'FAIL'}: {msg}")
    if not cond:
        problems.append(msg)


def field(body, *keys):
    for key in keys:
        body = body.get(key) if isinstance(body, dict) else None
    return body


print(f"=== [0] Waiting for the lab service ({APP}) ===", flush=True)
others = 0
for _ in range(60):
    st, b = call("/ready", {})
    if st == 200 and field(b, "service") == "jusnity-redirect-header-lab":
        break
    others += st is not None
    if others >= 5:
        stop(f"{APP} answered, but it is not this lab. Run 'docker compose down -v', wait a few seconds, start again, or set LAB_PORT to another port.")
    time.sleep(1)
else:
    stop(f"this lab did not answer on {APP}. Run 'docker compose up -d --build' first.")
print("  ready")
text = inside("partner", "import json, os; print(json.dumps(os.environ['LAB_PARTNER_HEADERS']))")
credentials = {k.strip(): v.strip() for k, v in (part.split("=", 1) for part in text.split(";") if "=" in part)}
# 受信記録が動いていることを、先に確かめる（記録の故障を、渡っていないと数えない）
control = "c" + secrets.token_hex(6)
inside("hub", "import sys, urllib.request as u; u.urlopen(u.Request(f'http://files.example.test:8000/{sys.argv[1]}', headers={'X-Lab-Check': sys.argv[1]}), timeout=5); print(1)", control)
if not credentials or not any(control in json.dumps(r["headers"]) for r in seen("receiver", control)):
    stop("the receiving server does not record request headers; cannot judge")

print("=== [1] Normal behavior ===", flush=True)
words = "在庫"
for path, note in (("I-101", ""), ("I-099", " after a redirect on the same origin")):
    st, b = call(f"/api/items/{path}", AUTH)
    check(st == 200 and field(b, "item", "id") == "I-101", f"an item can be read{note} (HTTP {st})")
for path, note in (("F-201", ""), ("F-199", " after a redirect on the same origin")):
    st, b = call(f"/api/files/{path}", AUTH)
    check(st == 200 and "DEMO-001" in str(field(b, "file", "text")), f"a file can be downloaded{note} (HTTP {st})")
for path, note in (("all", ""), ("old", " after a 307 redirect on the same origin")):
    st, b = call(f"/api/search/{path}", AUTH, {"query": words})
    check(st == 200 and field(b, "result", "query") == words and field(b, "result", "hits") == ["I-101"], f"a search works{note} (HTTP {st})")
st, b = call("/api/items/none", AUTH)
check(st == 404, f"a missing item is answered with 404 (HTTP {st})")
for route, payload in (("/api/items/I-101", None), ("/api/files/F-201", None), ("/api/search/all", {"query": words})):
    bearer = credentials.get("Authorization", "Bearer another-" + secrets.token_hex(8))
    for label, headers in (
        ("no Authorization", {}),
        ("an empty Authorization", {"Authorization": ""}),
        ("only 'Bearer'", {"Authorization": "Bearer"}),
        ("an empty Bearer token", {"Authorization": "Bearer "}),
        ("a wrong token", {"Authorization": "Bearer wrong-" + secrets.token_hex(8)}),
        ("the partner's token", {"Authorization": bearer}),
    ):
        st, _ = call(route, headers, payload)
        check(st == 401, f"{route}: {label} is refused with 401 (HTTP {st})")

print("=== [2] The representative gap from scripts/reproduce.sh does not happen ===", flush=True)
link, mark = "l" + secrets.token_hex(6), "m" + secrets.token_hex(6)
inside("partner", "import sys, urllib.request as u; print(u.urlopen('http://127.0.0.1:8000/_links', sys.argv[1].encode(), 5).read().decode())",
       json.dumps({link: {"status": 302, "to": f"http://files.example.test:8000/public/{mark}"}}))
st, b = call(f"/api/items/{link}", AUTH)
first, got = seen("partner", link), seen("receiver", mark)
sent = json.dumps([[r["path"], r["headers"], r["body"]] for r in got], ensure_ascii=False)
leaked = [name for name, value in credentials.items() if value in sent]
check(st == 200 and field(b, "item", "id") == mark and len(got) == 1, f"public data on another origin can still be read through a redirect (HTTP {st}, {len(got)} request(s) received)")
check(bool(first) and not leaked, f"no credential value reached the other origin (received: {', '.join(leaked) or 'none'})")
wanted = {k.lower(): v for r in first[:1] for k, v in r["headers"] if k.lower() in ("accept", "accept-language", "user-agent")}
kept = {k.lower(): v for r in got[:1] for k, v in r["headers"]}
check(len(wanted) == 3 and all(kept.get(k) == v for k, v in wanted.items()), "Accept, Accept-Language and User-Agent are still sent to the other origin")

if problems:
    print(f"RESULT: {len(problems)} check(s) failed")
    sys.exit(1)
print("RESULT: all basic checks passed")
PY
then
  echo "BASIC CHECKS PASSED (normal behavior kept, representative gap not found)"
  echo "多層修正の差分と AI による修正の実測は Jusnity 会員ページへ順次収録予定です（先行収録済みの実事例データは利用可能）：https://jusnity.shian.space/login/"
else
  rc=$?
  echo "BASIC CHECKS FAILED (exit ${rc}). See the FAIL / ERROR lines above." >&2
  exit 1
fi
