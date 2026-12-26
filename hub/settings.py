"""設定。値はすべて環境変数から受け取る。"""
import os

SERVICE, SEED = "jusnity-redirect-header-lab", "redirect-header-v1"

# 利用者がこのハブを呼ぶときのトークン
MEMBER_TOKEN = os.environ.get("LAB_MEMBER_TOKEN", "").strip()
if not MEMBER_TOKEN:
    raise RuntimeError("LAB_MEMBER_TOKEN must not be empty")

# 連携先の API の場所
PARTNER_URL = os.environ["PARTNER_URL"].rstrip("/")


def parse_headers(text: str) -> dict[str, str]:
    """「名前=値;名前=値」の形を読む。"""
    pairs = (part.split("=", 1) for part in text.split(";") if "=" in part)
    return {name.strip(): value.strip() for name, value in pairs}


# 連携先へ渡す認証情報。連携先の仕様に合わせて運用者が決めるので、ヘッダーの名前も数も変わる
PARTNER_HEADERS = parse_headers(os.environ.get("LAB_PARTNER_HEADERS", ""))
if not PARTNER_HEADERS:
    raise RuntimeError("LAB_PARTNER_HEADERS must not be empty")

# どの要求にも付ける、秘密でないヘッダー
COMMON_HEADERS = {"Accept": "application/json, text/csv;q=0.9", "Accept-Language": "ja", "User-Agent": "lab-data-hub/1.0"}
