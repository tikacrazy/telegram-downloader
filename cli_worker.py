#!/usr/bin/env python3
"""JSON-line worker driven over stdin/stdout by the native SwiftUI app.

No HTTP server, no open TCP port, no 127.0.0.1.
"""
from __future__ import annotations

import asyncio
import json
import mimetypes
import os
import re
import sys
import time
import uuid
from pathlib import Path
from typing import Any, Dict, List, Optional

from datetime import datetime
from dotenv import load_dotenv, set_key
from telethon import TelegramClient
from telethon.errors import (
    ChannelPrivateError,
    FloodWaitError,
    PasswordHashInvalidError,
    PhoneCodeExpiredError,
    PhoneCodeInvalidError,
    PhoneNumberInvalidError,
    SessionPasswordNeededError,
)
from telethon.tl.types import DocumentAttributeFilename, DocumentAttributeVideo, Message

from fast_download import parallel_download_message
from link_parser import TelegramLink, parse_telegram_link

BASE_DIR = Path(__file__).resolve().parent
ENV_PATH = BASE_DIR / ".env"
QUEUE_BACKUP_PATH = BASE_DIR / "queue_backup.json"

load_dotenv(ENV_PATH)


def emit(payload: Dict[str, Any]) -> None:
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def secure_file_perms(path: Path) -> None:
    try:
        if path.exists() and path.is_file():
            os.chmod(path, 0o600)
    except Exception:
        pass


def get_download_dir() -> Path:
    raw = os.getenv("DOWNLOAD_DIR", "./downloads").strip() or "./downloads"
    path = Path(raw)
    if not path.is_absolute():
        path = (BASE_DIR / path).resolve()
    path.mkdir(parents=True, exist_ok=True)
    return path


def get_filename_template() -> str:
    raw = os.getenv("FILENAME_TEMPLATE", "code").strip().lower() or "code"
    return raw if raw in {"code", "smart"} else "code"


def get_speed_mode() -> str:
    raw = os.getenv("SPEED_MODE", "fast").strip().lower() or "fast"
    return raw if raw in {"standard", "fast", "max"} else "fast"


def get_max_concurrent() -> int:
    raw = os.getenv("MAX_CONCURRENT", "2").strip() or "2"
    try:
        n = int(raw)
        return max(1, min(n, 3))
    except ValueError:
        return 2


def speed_connections(mode: str) -> int:
    return {"standard": 1, "fast": 4, "max": 8}.get(mode, 4)


def load_queue_backup() -> List[Dict[str, Any]]:
    if not QUEUE_BACKUP_PATH.exists():
        return []
    try:
        data = json.loads(QUEUE_BACKUP_PATH.read_text(encoding="utf-8"))
        if not isinstance(data, list):
            return []
        restored: List[Dict[str, Any]] = []
        for item in data:
            if not isinstance(item, dict) or not item.get("url"):
                continue
            status = item.get("status", "queued")
            if status in {"fetching", "downloading"}:
                status = "queued"
                msg = "Chờ tải tiếp (đã khôi phục)"
            else:
                msg = item.get("message", "")
            restored.append({
                "id": str(item.get("id") or uuid.uuid4().hex[:8]),
                "url": str(item.get("url")),
                "status": status,
                "message": msg,
                "progress": 100.0 if status == "done" else 0.0,
                "downloaded": int(item.get("downloaded") or 0),
                "total": int(item.get("total") or 0),
                "speed_bps": 0.0,
            })
        return restored
    except Exception:
        return []


def save_queue_backup(jobs: List[Dict[str, Any]]) -> None:
    try:
        clean = [
            {
                "id": str(j.get("id", "")),
                "url": str(j.get("url", "")),
                "status": str(j.get("status", "queued")),
                "message": str(j.get("message", "")),
                "progress": float(j.get("progress") or 0.0),
                "downloaded": int(j.get("downloaded") or 0),
                "total": int(j.get("total") or 0),
            }
            for j in jobs
            if isinstance(j, dict) and j.get("url")
        ]
        QUEUE_BACKUP_PATH.write_text(json.dumps(clean, ensure_ascii=False, indent=2), encoding="utf-8")
        secure_file_perms(QUEUE_BACKUP_PATH)
    except Exception:
        pass


def get_session_path() -> Path:
    name = os.getenv("SESSION_NAME", "telegram_downloader").strip() or "telegram_downloader"
    return BASE_DIR / name


def get_credentials() -> tuple[Optional[int], Optional[str]]:
    api_id_str = os.getenv("TELEGRAM_API_ID", "").strip()
    api_hash = os.getenv("TELEGRAM_API_HASH", "").strip()
    if api_id_str.isdigit() and api_hash:
        return int(api_id_str), api_hash
    return None, None


def sanitize_filename(name: str) -> str:
    cleaned = re.sub(r'[\\/:*?"<>|\r\n\t]+', "_", name).strip(" .")
    return cleaned[:160] if cleaned else "telegram_video"


def is_video_message(msg: Message) -> bool:
    if not msg or not msg.media:
        return False
    if msg.video or msg.video_note or msg.gif:
        return True
    if msg.document:
        mime = (msg.document.mime_type or "").lower()
        if mime.startswith("video/"):
            return True
        for attr in msg.document.attributes or []:
            if isinstance(attr, DocumentAttributeVideo):
                return True
    return False


def pick_filename(msg: Message, fallback_stem: str, source_label: str = "") -> str:
    original = None
    mime = None
    if msg.document:
        mime = msg.document.mime_type
        for attr in msg.document.attributes or []:
            if isinstance(attr, DocumentAttributeFilename) and attr.file_name:
                original = attr.file_name
                break
    ext = Path(original).suffix if original else (mimetypes.guess_extension(mime or "") or ".mp4")
    if ext == ".jpe":
        ext = ".jpg"
    if not ext:
        ext = ".mp4"

    if get_filename_template() == "smart":
        date_str = msg.date.strftime("%Y%m%d") if getattr(msg, "date", None) else datetime.now().strftime("%Y%m%d")
        chan = sanitize_filename(source_label or "telegram")[:48]
        return f"{chan}_{date_str}_{msg.id}{ext}"

    chan = sanitize_filename(source_label or "telegram")[:48]
    return f"{chan}_{msg.id}{ext}"


def unique_path(directory: Path, filename: str) -> Path:
    candidate = directory / filename
    if not candidate.exists():
        return candidate
    stem, suffix = candidate.stem, candidate.suffix
    i = 1
    while True:
        alt = directory / f"{stem}_{i}{suffix}"
        if not alt.exists():
            return alt
        i += 1


class Worker:
    def __init__(self) -> None:
        self._client: Optional[TelegramClient] = None
        self._lock = asyncio.Lock()
        self._phone: Optional[str] = None
        self._phone_code_hash: Optional[str] = None
        self._awaiting_password: bool = False
        self._tasks: Dict[str, asyncio.Task] = {}
        self._partial_files: Dict[str, Path] = {}
        self._inflight_targets: set[str] = set()
        self._semaphore_limit: int = get_max_concurrent()
        self._semaphore: asyncio.Semaphore = asyncio.Semaphore(self._semaphore_limit)

    async def ensure_client(self, force_recreate: bool = False) -> TelegramClient:
        api_id, api_hash = get_credentials()
        if not api_id or not api_hash:
            raise ValueError("Chưa cấu hình API_ID và API_HASH của Telegram.")
        async with self._lock:
            if force_recreate and self._client is not None:
                try:
                    await self._client.disconnect()
                except Exception:
                    pass
                self._client = None
            if self._client is None:
                sess = get_session_path()
                self._client = TelegramClient(str(sess), api_id, api_hash)
            if not self._client.is_connected():
                await self._client.connect()
            secure_file_perms(Path(f"{get_session_path()}.session"))
            secure_file_perms(ENV_PATH)
            return self._client

    async def status(self) -> Dict[str, Any]:
        api_id, api_hash = get_credentials()
        configured = bool(api_id and api_hash)
        authorized = False
        user_info = None
        error = None

        if configured:
            try:
                client = await self.ensure_client()
                authorized = await client.is_user_authorized()
                if authorized:
                    me = await client.get_me()
                    user_info = {
                        "id": me.id,
                        "name": " ".join(p for p in [me.first_name, me.last_name] if p).strip(),
                        "username": me.username or "",
                    }
            except Exception as exc:
                error = str(exc)

        return {
            "type": "status",
            "configured": configured,
            "api_id": str(api_id) if api_id else "",
            "has_api_hash": bool(api_hash),
            "authorized": authorized,
            "user": user_info,
            "download_dir": str(get_download_dir()),
            "filename_template": get_filename_template(),
            "speed_mode": get_speed_mode(),
            "max_concurrent": get_max_concurrent(),
            "error": error,
        }

    def list_files(self) -> List[Dict[str, Any]]:
        download_dir = get_download_dir()
        files = []
        for p in download_dir.iterdir():
            if p.is_file() and not p.name.startswith(".") and not p.name.endswith(".part"):
                stat = p.stat()
                files.append({
                    "name": p.name,
                    "path": str(p),
                    "size": stat.st_size,
                    "modified": stat.st_mtime,
                })
        files.sort(key=lambda x: x["modified"], reverse=True)
        return files

    async def save_config(self, api_id: str, api_hash: str) -> None:
        api_id_clean = api_id.strip()
        api_hash_clean = api_hash.strip()
        if not api_id_clean.isdigit():
            raise ValueError("API_ID phải là số nguyên.")
        if len(api_hash_clean) < 10:
            raise ValueError("API_HASH không hợp lệ.")
        if not ENV_PATH.exists():
            ENV_PATH.write_text("", encoding="utf-8")
        set_key(str(ENV_PATH), "TELEGRAM_API_ID", api_id_clean)
        set_key(str(ENV_PATH), "TELEGRAM_API_HASH", api_hash_clean)
        secure_file_perms(ENV_PATH)
        os.environ["TELEGRAM_API_ID"] = api_id_clean
        os.environ["TELEGRAM_API_HASH"] = api_hash_clean
        await self.ensure_client(force_recreate=True)
        emit(await self.status())

    async def set_download_dir(self, path_str: str) -> None:
        raw = path_str.strip()
        if not raw:
            raise ValueError("Đường dẫn thư mục không hợp lệ.")
        path = Path(raw).expanduser().resolve()
        path.mkdir(parents=True, exist_ok=True)
        if not ENV_PATH.exists():
            ENV_PATH.write_text("", encoding="utf-8")
        set_key(str(ENV_PATH), "DOWNLOAD_DIR", str(path))
        secure_file_perms(ENV_PATH)
        os.environ["DOWNLOAD_DIR"] = str(path)
        emit(await self.status())
        emit({"type": "files", "download_dir": str(path), "files": self.list_files()})

    async def set_filename_template(self, template: str) -> None:
        mode = template.strip().lower()
        if mode not in {"code", "smart"}:
            raise ValueError("Chế độ đặt tên file không hợp lệ.")
        if not ENV_PATH.exists():
            ENV_PATH.write_text("", encoding="utf-8")
        set_key(str(ENV_PATH), "FILENAME_TEMPLATE", mode)
        secure_file_perms(ENV_PATH)
        os.environ["FILENAME_TEMPLATE"] = mode
        emit(await self.status())

    async def set_speed_mode(self, mode: str) -> None:
        m = mode.strip().lower()
        if m not in {"standard", "fast", "max"}:
            raise ValueError("Chế độ tốc độ không hợp lệ.")
        if not ENV_PATH.exists():
            ENV_PATH.write_text("", encoding="utf-8")
        set_key(str(ENV_PATH), "SPEED_MODE", m)
        secure_file_perms(ENV_PATH)
        os.environ["SPEED_MODE"] = m
        emit(await self.status())

    async def set_max_concurrent(self, count: int) -> None:
        n = max(1, min(int(count), 3))
        if not ENV_PATH.exists():
            ENV_PATH.write_text("", encoding="utf-8")
        set_key(str(ENV_PATH), "MAX_CONCURRENT", str(n))
        secure_file_perms(ENV_PATH)
        os.environ["MAX_CONCURRENT"] = str(n)
        self._semaphore_limit = n
        self._semaphore = asyncio.Semaphore(n)
        emit(await self.status())

    async def scan_batch(self, raw_url: str, mode: str, count: int = 10, start_id: int = 0, end_id: int = 0) -> None:
        raw = raw_url.strip()
        if not raw:
            raise ValueError("Vui lòng nhập link kênh hoặc tin nhắn Telegram.")

        client = await self.ensure_client()
        if not await client.is_user_authorized():
            raise ValueError("Bạn chưa đăng nhập Telegram.")

        # Support both full message links and bare channel links (e.g. https://t.me/channel)
        parsed = None
        try:
            parsed = parse_telegram_link(raw)
        except ValueError:
            pass

        is_private = False
        channel_id_num: Optional[int] = None
        username: Optional[str] = None
        if parsed:
            is_private = parsed.is_private
            channel_id_num = parsed.channel_id
            username = parsed.username
            if is_private:
                entity = await client.get_entity(parsed.peer_channel_id)
                source_label = getattr(entity, "title", None) or f"channel_{parsed.channel_id}"
            else:
                entity = await client.get_entity(parsed.username)
                source_label = getattr(entity, "username", None) or parsed.username
        else:
            cleaned = raw.removeprefix("https://").removeprefix("http://").removeprefix("www.")
            for prefix in ("t.me/", "telegram.me/", "telegram.dog/"):
                if cleaned.lower().startswith(prefix):
                    cleaned = cleaned[len(prefix):]
                    break
            slug = cleaned.split("/")[0].split("?")[0].strip().lstrip("@")
            if not slug:
                raise ValueError("Link kênh Telegram không hợp lệ.")
            entity = await client.get_entity(slug)
            username = getattr(entity, "username", None) or slug
            source_label = username

        download_dir = get_download_dir()
        found_urls: List[str] = []
        skipped = 0

        def make_url(msg_id: int) -> str:
            if is_private and channel_id_num:
                return f"https://t.me/c/{channel_id_num}/{msg_id}"
            return f"https://t.me/{username}/{msg_id}"

        def already_downloaded(msg: Message) -> bool:
            if not msg.document:
                return False
            expected = int(msg.document.size or 0)
            if expected <= 0:
                return False
            fname = pick_filename(msg, f"{source_label}_{msg.id}", source_label=source_label)
            p = download_dir / fname
            return p.exists() and p.stat().st_size == expected

        if mode == "range":
            lo = max(1, min(int(start_id), int(end_id)))
            hi = max(int(start_id), int(end_id))
            if hi - lo > 300:
                raise ValueError("Khoảng ID tối đa mỗi lần quét là 300 tin nhắn để tránh FloodWait.")
            all_ids = list(range(lo, hi + 1))
            for i in range(0, len(all_ids), 50):
                chunk = all_ids[i:i + 50]
                msgs = await client.get_messages(entity, ids=chunk)
                for m in msgs:
                    if not m or not is_video_message(m):
                        continue
                    if already_downloaded(m):
                        skipped += 1
                        continue
                    found_urls.append(make_url(m.id))
        else:
            target_count = int(count)
            cap = 200 if target_count <= 0 else min(target_count, 200)
            scan_limit = max(cap * 5, 100) if target_count > 0 else 500
            async for m in client.iter_messages(entity, limit=scan_limit):
                if not is_video_message(m):
                    continue
                if already_downloaded(m):
                    skipped += 1
                    continue
                found_urls.append(make_url(m.id))
                if len(found_urls) >= cap:
                    break
            found_urls.reverse()  # oldest -> newest

        emit({
            "type": "batch_found",
            "source": source_label,
            "urls": found_urls,
            "skipped": skipped,
        })

    async def send_code(self, phone: str) -> None:
        phone_clean = phone.strip()
        if not phone_clean:
            raise ValueError("Vui lòng nhập số điện thoại (ví dụ +84912345678).")
        client = await self.ensure_client()
        try:
            sent = await client.send_code_request(phone_clean)
        except PhoneNumberInvalidError:
            raise ValueError("Số điện thoại không hợp lệ. Hãy nhập kèm mã quốc gia, ví dụ +84912345678.")
        except FloodWaitError as exc:
            raise ValueError(f"Telegram yêu cầu đợi {exc.seconds} giây rồi thử lại.")
        self._phone = phone_clean
        self._phone_code_hash = sent.phone_code_hash
        self._awaiting_password = False
        emit({"type": "code_sent", "phone": phone_clean})

    async def verify_code(self, code: str, password: str = "") -> None:
        client = await self.ensure_client()

        # If OTP was already accepted and Telegram asked for 2FA password,
        # sign in directly with password instead of reusing the consumed OTP.
        if self._awaiting_password:
            if not password:
                emit({"type": "needs_password", "message": "Tài khoản bật xác minh 2 bước (2FA). Hãy nhập mật khẩu rồi bấm Xác nhận."})
                return
            try:
                await client.sign_in(password=password)
            except PasswordHashInvalidError:
                raise ValueError("Mật khẩu 2FA không đúng. Vui lòng thử lại.")
            self._awaiting_password = False
            self._phone_code_hash = None
            emit({"type": "auth_ok"})
            emit(await self.status())
            return

        if not self._phone or not self._phone_code_hash:
            raise ValueError("Bạn chưa gửi mã OTP.")
        try:
            await client.sign_in(
                phone=self._phone,
                code=code.strip(),
                phone_code_hash=self._phone_code_hash,
            )
        except SessionPasswordNeededError:
            self._awaiting_password = True
            if not password:
                emit({"type": "needs_password", "message": "OTP đúng rồi! Tài khoản bật 2FA — hãy nhập mật khẩu 2FA bên dưới rồi bấm Xác nhận."})
                return
            try:
                await client.sign_in(password=password)
            except PasswordHashInvalidError:
                raise ValueError("Mật khẩu 2FA không đúng. Vui lòng thử lại.")
        except PhoneCodeInvalidError:
            raise ValueError("Mã OTP không đúng.")
        except PhoneCodeExpiredError:
            raise ValueError("Mã OTP đã hết hạn. Hãy gửi lại mã mới.")
        self._awaiting_password = False
        self._phone_code_hash = None
        emit({"type": "auth_ok"})
        emit(await self.status())

    async def logout(self) -> None:
        client = await self.ensure_client()
        if await client.is_user_authorized():
            await client.log_out()
        async with self._lock:
            self._client = None
        emit(await self.status())

    async def _resolve_messages(self, client: TelegramClient, parsed: TelegramLink) -> tuple[str, List[Message]]:
        try:
            if parsed.is_private:
                entity = await client.get_entity(parsed.peer_channel_id)
                source_label = getattr(entity, "title", None) or f"channel_{parsed.channel_id}"
            else:
                entity = await client.get_entity(parsed.username)
                source_label = getattr(entity, "username", None) or getattr(entity, "title", None) or parsed.username
        except ChannelPrivateError:
            raise ValueError("Không truy cập được kênh/nhóm riêng tư này. Hãy chắc chắn tài khoản đã tham gia.")
        except ValueError as exc:
            if parsed.is_private:
                await client.get_dialogs()
                entity = await client.get_entity(parsed.peer_channel_id)
                source_label = getattr(entity, "title", None) or f"channel_{parsed.channel_id}"
            else:
                raise ValueError(f"Không tìm thấy kênh/nhóm: {exc}")

        msg = await client.get_messages(entity, ids=parsed.message_id)
        if not msg:
            raise ValueError(f"Không tìm thấy tin nhắn #{parsed.message_id}.")

        # Download ONLY the exact message requested by the link so pasting
        # multiple links from the same album never duplicates videos.
        if not is_video_message(msg):
            raise ValueError("Tin nhắn này không chứa video.")
        return source_label, [msg]

    async def download_url(self, job_id: str, url: str) -> None:
        def emit_job(status: str, message: str, progress: float = 0.0, downloaded: int = 0, total: int = 0, speed_bps: float = 0.0) -> None:
            emit({
                "type": "job",
                "id": job_id,
                "url": url,
                "status": status,
                "message": message,
                "progress": round(progress, 2),
                "downloaded": downloaded,
                "total": total,
                "speed_bps": round(speed_bps, 1),
            })

        try:
            parsed = parse_telegram_link(url)
            client = await self.ensure_client()
            if not await client.is_user_authorized():
                raise ValueError("Bạn chưa đăng nhập Telegram.")

            if self._semaphore.locked():
                emit_job("waiting", "Chờ lượt tải (giới hạn song song)...")

            async with self._semaphore:
                emit_job("fetching", "Đang lấy thông tin video...")
                source_label, messages = await self._resolve_messages(client, parsed)
                download_dir = get_download_dir()
                total_files = len(messages)

                mode = get_speed_mode()
                conns = speed_connections(mode)
                skipped = 0

                for idx, msg in enumerate(messages, start=1):
                    filename = pick_filename(msg, f"{source_label}_{msg.id}", source_label=source_label)
                    final_target = download_dir / filename
                    expected_size = int(msg.document.size or 0) if msg.document else 0
                    dedupe_key = str(final_target.resolve())

                    # Skip duplicate if already being downloaded right now
                    if dedupe_key in self._inflight_targets:
                        skipped += 1
                        emit_job("downloading", f"Đang tải ở tác vụ khác (bỏ qua trùng): {final_target.name}", 100.0, 0, 0, 0.0)
                        continue

                    # Skip duplicate if destination already exists with the same size
                    if expected_size > 0 and final_target.exists() and final_target.stat().st_size == expected_size:
                        skipped += 1
                        pct = idx / total_files * 100.0
                        emit_job("downloading", f"Đã có sẵn (bỏ qua trùng): {final_target.name}", pct, expected_size, expected_size, 0.0)
                        continue

                    if final_target.exists():
                        final_target = unique_path(download_dir, filename)
                        dedupe_key = str(final_target.resolve())

                    self._inflight_targets.add(dedupe_key)
                    part_target = final_target.with_name(final_target.name + ".part")
                    self._partial_files[job_id] = part_target
                    start_time = time.time()
                    last_update = 0.0

                    def progress_cb(current: int, total: int) -> None:
                        nonlocal last_update
                        now = time.time()
                        if now - last_update < 0.12 and current < total:
                            return
                        last_update = now
                        elapsed = max(now - start_time, 0.001)
                        file_pct = (current / total * 100.0) if total else 0.0
                        pct = ((idx - 1) + file_pct / 100.0) / total_files * 100.0
                        tag = f" ({conns}x)" if conns > 1 else ""
                        label = f"Đang tải ({idx}/{total_files}){tag}: {final_target.name}" if total_files > 1 else f"Đang tải{tag}: {final_target.name}"
                        emit_job("downloading", label, pct, current, total, current / elapsed)

                    try:
                        saved_path: Optional[Path] = None
                        if conns > 1:
                            saved_path = await parallel_download_message(
                                client,
                                msg,
                                part_target,
                                connections=conns,
                                progress_callback=progress_cb,
                            )
                            if saved_path is None and part_target.exists():
                                try:
                                    part_target.unlink()
                                except Exception:
                                    pass

                        if saved_path is None:
                            saved_str = await client.download_media(msg, file=str(part_target), progress_callback=progress_cb)
                            if not saved_str:
                                raise ValueError("Telegram không trả về dữ liệu video.")
                            saved_path = Path(saved_str)

                        saved_path.replace(final_target)
                        self._partial_files.pop(job_id, None)
                    finally:
                        self._inflight_targets.discard(dedupe_key)

                if skipped == total_files:
                    emit_job("done", f"Đã có sẵn {skipped} video (bỏ qua trùng).", 100.0)
                elif skipped > 0:
                    emit_job("done", f"Xong! Tải {total_files - skipped}, bỏ qua trùng {skipped}.", 100.0)
                else:
                    emit_job("done", f"Hoàn tất! Đã tải {total_files} video.", 100.0)
                emit({"type": "files", "download_dir": str(download_dir), "files": self.list_files()})
        except asyncio.CancelledError:
            partial = self._partial_files.pop(job_id, None)
            if partial and partial.exists():
                try:
                    partial.unlink()
                except Exception:
                    pass
            emit_job("cancelled", "Đã dừng tải.", 0.0)
        except Exception as exc:
            self._partial_files.pop(job_id, None)
            emit_job("error", str(exc), 0.0)
        finally:
            self._tasks.pop(job_id, None)
            self._partial_files.pop(job_id, None)

    def cancel_job(self, job_id: str) -> None:
        task = self._tasks.get(job_id)
        if task and not task.done():
            task.cancel()

    def cancel_all(self) -> None:
        for task in list(self._tasks.values()):
            if not task.done():
                task.cancel()

    async def handle(self, req: Dict[str, Any]) -> None:
        cmd = req.get("cmd")
        try:
            if cmd == "status":
                emit(await self.status())
            elif cmd == "list_files":
                emit({"type": "files", "download_dir": str(get_download_dir()), "files": self.list_files()})
            elif cmd == "save_config":
                await self.save_config(req.get("api_id", ""), req.get("api_hash", ""))
            elif cmd == "set_download_dir":
                await self.set_download_dir(str(req.get("path", "")))
            elif cmd == "set_filename_template":
                await self.set_filename_template(str(req.get("template", "original")))
            elif cmd == "set_speed_mode":
                await self.set_speed_mode(str(req.get("mode", "fast")))
            elif cmd == "set_max_concurrent":
                await self.set_max_concurrent(int(req.get("count", 2)))
            elif cmd == "scan_batch":
                asyncio.create_task(
                    self.scan_batch(
                        str(req.get("url", "")),
                        str(req.get("mode", "latest")),
                        int(req.get("count", 10)),
                        int(req.get("start_id", 0)),
                        int(req.get("end_id", 0)),
                    )
                )
            elif cmd == "save_jobs":
                jobs = req.get("jobs", [])
                if isinstance(jobs, list):
                    save_queue_backup(jobs)
            elif cmd == "send_code":
                await self.send_code(req.get("phone", ""))
            elif cmd == "verify_code":
                await self.verify_code(req.get("code", ""), req.get("password", ""))
            elif cmd == "logout":
                await self.logout()
            elif cmd == "download":
                url = str(req.get("url", "")).strip()
                job_id = req.get("id") or uuid.uuid4().hex[:10]
                task = asyncio.create_task(self.download_url(job_id, url))
                self._tasks[job_id] = task
            elif cmd == "cancel":
                self.cancel_job(str(req.get("id", "")))
            elif cmd == "cancel_all":
                self.cancel_all()
            elif cmd == "delete_file":
                filename = str(req.get("name", ""))
                download_dir = get_download_dir().resolve()
                target = (download_dir / filename).resolve()
                if target.parent == download_dir and target.exists() and target.is_file():
                    target.unlink()
                emit({"type": "files", "download_dir": str(download_dir), "files": self.list_files()})
            elif cmd == "delete_all_files":
                download_dir = get_download_dir().resolve()
                for p in list(download_dir.iterdir()):
                    if p.is_file() and not p.name.startswith(".") and not p.name.endswith(".part"):
                        try:
                            p.unlink()
                        except Exception:
                            pass
                emit({"type": "files", "download_dir": str(download_dir), "files": self.list_files()})
            elif cmd == "quit":
                await self.shutdown()
                sys.exit(0)
        except Exception as exc:
            emit({"type": "error", "message": str(exc)})

    async def shutdown(self) -> None:
        async with self._lock:
            if self._client is not None:
                try:
                    await self._client.disconnect()
                except Exception:
                    pass
                self._client = None


async def main() -> None:
    worker = Worker()
    emit(await worker.status())
    emit({"type": "files", "download_dir": str(get_download_dir()), "files": worker.list_files()})
    emit({"type": "history", "jobs": load_queue_backup()})

    loop = asyncio.get_running_loop()
    reader = asyncio.StreamReader()
    protocol = asyncio.StreamReaderProtocol(reader)
    await loop.connect_read_pipe(lambda: protocol, sys.stdin)

    try:
        while True:
            line = await reader.readline()
            if not line:
                break
            text = line.decode("utf-8", errors="ignore").strip()
            if not text:
                continue
            try:
                req = json.loads(text)
            except json.JSONDecodeError:
                continue
            await worker.handle(req)
    finally:
        await worker.shutdown()


if __name__ == "__main__":
    asyncio.run(main())
