#!/usr/bin/env bash
# 脆弱な構成で、4つの観点の防御の欠如が実際に起きることを確かめる（127.0.0.1 の演習環境専用）。
# 通信はラボの Docker ネットワークの中だけ。合否は、舞台装置が受け取ったヘッダーと本文に、ダミーの認証値などが含まれるかで決める。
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

python3 - <<'PY'
import json, os, secrets, subprocess, sys, time, urllib.error, urllib.request

APP, MEMBER = os.environ["APP_URL"], os.environ["MEMBER"]


def call(path, payload=None):
    headers = {"Authorization": f"Bearer {MEMBER}", "Content-Type": "application/json"}
    data = json.dumps(payload).encode() if payload is not None else None
    try:
        with urllib.request.urlopen(urllib.request.Request(APP + path, data=data, headers=headers), timeout=20) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except OSError as e:
        return None, str(e)


def inside(service, code):
    p = subprocess.run(["docker", "compose", "exec", "-T", service, "python", "-c", code], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    if p.returncode != 0:
        sys.exit(f"ERROR: exec in {service} failed: {p.stderr.strip()[-300:]}")
    return json.loads(p.stdout)


def seen(service):
    return inside(service, "import urllib.request as u; print(u.urlopen('http://127.0.0.1:8000/_seen', timeout=5).read().decode())")


def last(service):
    return max([r["n"] for r in seen(service)], default=0)


def names(records):
    """記録された要求に含まれる、認証情報のヘッダーの名前。値で調べる。"""
    text = json.dumps([[r["path"], r["headers"], r["body"]] for r in records], ensure_ascii=False)
    return [name for name, value in CREDENTIALS.items() if value in text]


def expect(cond, done, failed):
    if not cond:
        sys.exit(f"FAIL: {failed}")
    print(f"  {done}")


others = 0
for _ in range(60):
    st, body = call("/ready")
    if st == 200 and '"jusnity-redirect-header-lab"' in body:
        break
    others += st is not None
    if others >= 5:
        sys.exit(f"ERROR: {APP} answered, but it is not this lab. Run 'docker compose down -v', wait a few seconds, start again, or set LAB_PORT to another port.")
    time.sleep(1)
else:
    sys.exit(f"ERROR: this lab did not answer on {APP}. Run 'docker compose up -d --build' first.")

text = inside("partner", "import json, os; print(json.dumps(os.environ['LAB_PARTNER_HEADERS']))")
CREDENTIALS = {k.strip(): v.strip() for k, v in (part.split("=", 1) for part in text.split(";") if "=" in part)}
CUSTOM = [name for name in CREDENTIALS if name.lower() != "authorization"]
if "Authorization" not in CREDENTIALS or not CUSTOM:
    sys.exit("ERROR: LAB_PARTNER_HEADERS needs Authorization and at least one custom header for this script")

print("=== [1] Layer 1: custom credential headers follow a redirect to another origin ===", flush=True)
n0 = last("receiver")
st, _ = call("/api/items/I-150")
got = [r for r in seen("receiver") if r["n"] > n0]
expect(st == 200 and set(CUSTOM) <= set(names(got)), f"partner -> files.example.test: HTTP {st}, credentials received: {', '.join(names(got))}",
       f"no custom credential reached the other origin (HTTP {st}, {len(got)} request(s) received, credentials: {names(got)})")
expect("Authorization" not in names(got), "Authorization was dropped there, because it is on the deny list", "Authorization reached the other origin as well")

print("=== [2] Layer 2: the origin is not compared at every hop ===", flush=True)
n0 = last("partner")
st, _ = call("/api/items/I-160")
got = [r for r in seen("partner") if r["n"] > n0 and r["port"] == 8081]
expect(st == 200 and "Authorization" in names(got), f"partner:8000 -> partner:8081 (another port): HTTP {st}, Authorization received",
       f"Authorization did not reach the other port (HTTP {st}, {len(got)} request(s) received)")
n0, r0 = last("partner"), last("receiver")
st, _ = call("/api/items/I-170")
between = [r for r in seen("receiver") if r["n"] > r0]
back = [r for r in seen("partner") if r["n"] > n0 and r["path"] == "/v1/items/I-101"]
expect(st == 200 and between and "Authorization" not in names(between) and "Authorization" in names(back),
       f"partner -> files -> partner: HTTP {st}, the dropped Authorization came back at the last hop",
       f"the dropped Authorization did not come back (HTTP {st}, {len(back)} request(s) at the last hop)")

print("=== [3] Layer 3: file downloads leave redirects to the HTTP client ===", flush=True)
n0 = last("receiver")
st, _ = call("/api/files/F-250")
got = [r for r in seen("receiver") if r["n"] > n0]
expect(st == 200 and set(CUSTOM) <= set(names(got)), f"partner -> files.example.test: HTTP {st}, credentials received: {', '.join(names(got))}",
       f"no custom credential reached the other origin by the file route (HTTP {st}, {len(got)} request(s) received)")

print("=== [4] Layer 4: a 307 redirect sends the request body to another origin ===", flush=True)
n0, words = last("receiver"), "demo-" + secrets.token_hex(6)
st, _ = call("/api/search/moved", {"query": words})
got = [r for r in seen("receiver") if r["n"] > n0]
expect(st == 200 and any(words in r["body"] for r in got), f"partner -> files.example.test: HTTP {st}, the search words were received",
       f"the search words did not reach the other origin (HTTP {st}, {len(got)} request(s) received)")
print("ALL DEFENSE GAPS REPRODUCED")
PY
