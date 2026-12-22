from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Optional
from urllib.parse import urlparse


@dataclass(frozen=True)
class TelegramLink:
    """Parsed Telegram message link."""

    raw_url: str
    is_private: bool
    message_id: int
    username: Optional[str] = None
    channel_id: Optional[int] = None  # Positive integer ID as in t.me/c/<id>/...
    topic_id: Optional[int] = None
    single: bool = False

    @property
    def peer_channel_id(self) -> Optional[int]:
        """Convert t.me/c/<id> to MTProto channel peer ID (-100<id>)."""
        if self.channel_id is None:
            return None
        return int(f"-100{self.channel_id}")


_RESERVED_PATHS = {
    "s",
    "c",
    "joinchat",
    "addstickers",
    "addemoji",
    "share",
    "iv",
    "proxy",
    "socks",
    "login",
    "confirmphone",
    "setlanguage",
    "addtheme",
    "bg",
    "nft",
    "boost",
}


def parse_telegram_link(url: str) -> TelegramLink:
    """Parse common Telegram message URL formats.

    Supported:
      - https://t.me/<username>/<msg_id>
      - https://t.me/<username>/<topic_id>/<msg_id>
      - https://t.me/s/<username>/<msg_id>
      - https://t.me/c/<channel_id>/<msg_id>
      - https://t.me/c/<channel_id>/<topic_id>/<msg_id>
      - Also accepts telegram.me / telegram.dog and optional ?single query.
    """
    raw = url.strip()
    if not raw:
        raise ValueError("Link Telegram không được để trống.")

    if not re.match(r"^https?://", raw, re.IGNORECASE):
        raw = f"https://{raw}"

    parsed = urlparse(raw)
    host = parsed.netloc.lower()
    if host.startswith("www."):
        host = host[4:]

    if host not in {"t.me", "telegram.me", "telegram.dog"}:
        raise ValueError(
            f"Domain không hợp lệ ({host}). Chỉ hỗ trợ link t.me, telegram.me, telegram.dog."
        )

    parts = [p for p in parsed.path.split("/") if p]
    single = "single" in parsed.query.lower().split("&") or "single=" in parsed.query.lower()

    if len(parts) < 2:
        raise ValueError(
            "Link thiếu message ID. Ví dụ đúng: https://t.me/channel/123 hoặc https://t.me/c/123456789/45"
        )

    # Private channel/supergroup: t.me/c/<channel_id>/<msg_id> or t.me/c/<channel_id>/<topic_id>/<msg_id>
    if parts[0].lower() == "c":
        if len(parts) == 3 and parts[1].isdigit() and parts[2].isdigit():
            return TelegramLink(
                raw_url=raw,
                is_private=True,
                channel_id=int(parts[1]),
                message_id=int(parts[2]),
                single=single,
            )
        if len(parts) == 4 and parts[1].isdigit() and parts[2].isdigit() and parts[3].isdigit():
            return TelegramLink(
                raw_url=raw,
                is_private=True,
                channel_id=int(parts[1]),
                topic_id=int(parts[2]),
                message_id=int(parts[3]),
                single=single,
            )
        raise ValueError(
            "Link kênh riêng tư không đúng định dạng. Ví dụ: https://t.me/c/123456789/45"
        )

    # Public web preview form: t.me/s/<username>/<msg_id>
    if parts[0].lower() == "s":
        parts = parts[1:]
        if len(parts) < 2:
            raise ValueError("Link t.me/s/... thiếu message ID.")

    username = parts[0]
    if username.lower() in _RESERVED_PATHS:
        raise ValueError(f"Không hỗ trợ loại link Telegram này (/{username}/...).")

    if not re.match(r"^[A-Za-z][A-Za-z0-9_]{3,}$", username):
        raise ValueError(f"Username kênh/nhóm không hợp lệ: @{username}")

    if len(parts) == 2 and parts[1].isdigit():
        return TelegramLink(
            raw_url=raw,
            is_private=False,
            username=username,
            message_id=int(parts[1]),
            single=single,
        )

    if len(parts) == 3 and parts[1].isdigit() and parts[2].isdigit():
        return TelegramLink(
            raw_url=raw,
            is_private=False,
            username=username,
            topic_id=int(parts[1]),
            message_id=int(parts[2]),
            single=single,
        )

    raise ValueError(
        "Định dạng link chưa được hỗ trợ. Ví dụ đúng: https://t.me/channel/123 hoặc https://t.me/c/123456789/45"
    )
