# Telegram Video Downloader (macOS Native)

Ứng dụng macOS gốc (AppKit/Cocoa) tải video từ link Telegram — hỗ trợ kênh công khai, riêng tư, topic, album, và kênh chặn lưu (nếu tài khoản đã tham gia).

- **Không dùng trình duyệt**, **không mở cổng mạng (`127.0.0.1`)**.
- Giao tiếp nội bộ giữa app macOS và `cli_worker.py` (Telethon) qua stdin/stdout.
- Hỗ trợ đăng nhập **2FA**, thanh tiến trình real-time, và nút **Dừng / Dừng tất cả**.

## Sử dụng
Double-click **`Telegram Video Downloader.app`**.

## Build lại từ source
```bash
./build.sh
```

## Bảo mật
- File `.env` và `*.session` chỉ lưu cục bộ trên máy Mac và đã nằm trong `.gitignore`.
- Tuyệt đối không chia sẻ file `*.session`. Để thu hồi quyền bất kỳ lúc nào: bấm **Đăng xuất** trong app hoặc vào Telegram → **Settings → Devices → Terminate Session**.
