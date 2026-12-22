# Telegram Video Downloader (macOS Native)

Ứng dụng **macOS gốc (AppKit/Cocoa)** giúp tải video từ link Telegram — hỗ trợ kênh công khai, kênh riêng tư, topic, và kênh chặn lưu nội dung (miễn tài khoản Telegram của bạn đã tham gia).

- **Không dùng trình duyệt**, **không mở cổng mạng (`127.0.0.1`)**.
- Giao tiếp nội bộ giữa app macOS và `cli_worker.py` (Telethon) qua **stdin/stdout JSON**.
- Hoạt động 100% cục bộ trên máy Mac, không gửi dữ liệu qua server trung gian.

## Tính năng nổi bật
- **Tải siêu tốc đa kết nối**: tùy chọn `Tiêu chuẩn (1x)`, `Nhanh (4x)`, `Tối đa (8x)` (MTProto `512 KB/chunk`, tự fallback về `download_media` nếu gặp lỗi).
- **Tải song song có kiểm soát**: giới hạn `1 / 2 / 3` video tải cùng lúc (`MAX_CONCURRENT`, mặc định `2`) để nhanh hơn mà hạn chế `FloodWait`.
- **Tải hàng loạt theo kênh / khoảng tin nhắn**: dán link kênh hoặc tin nhắn → quét **10 / 20 / 50 / tất cả gần đây (tối đa 200)** hoặc **theo khoảng ID (`#100` → `#150`)**, tự lọc video và bỏ qua file trùng/đã tải.
- **Hàng chờ (Queue) thông minh**: dán link → **Thêm vào hàng chờ** (chưa tải ngay), hỗ trợ **Tải từng link**, **Bắt đầu tải hàng chờ**, **Dừng / Dừng tất cả**, **Thử lại**, và tự lưu/khôi phục khi tắt app hoặc tắt máy.
- **Chống tải trùng & tải an toàn**: chỉ tải đúng 1 tin nhắn theo link (không tự bung trùng album), tải vào file `.part` tạm rồi mới đổi sang `.mp4` khi hoàn tất.
- **Đặt tên gọn gàng**: mặc định **`Kênh + mã ID`** (ví dụ `https://t.me/channel_name/123` → `channel_name_123.mp4`) hoặc **`Kênh + ngày + ID`**.
- **Quản lý video tiện lợi**: ảnh thumbnail + thời lượng + độ phân giải (`AVFoundation`), nút **AirDrop** gửi thẳng sang iPhone, **Xem**, **Finder**, **Xóa vĩnh viễn** và **Xóa vĩnh viễn tất cả** (xóa tận gốc, không qua Thùng rác, có hộp thoại xác nhận).
- **Menu Bar & thư mục tùy chỉnh**: chạy gọn trên thanh menu macOS (mở app, dán & tải nhanh, mở thư mục, cài đặt, thoát), hỗ trợ chọn thư mục lưu bất kỳ.
- **Đăng nhập Telegram hỗ trợ 2FA** + **Xuất backup link** ra file `.txt`.

## Yêu cầu
- macOS 14+ (Apple Silicon `arm64`)
- Xcode Command Line Tools (`clang`)
- Python 3.11+ (đã có `python3`)

## Cài đặt & Build từ source
```bash
# 1. Cài môi trường ảo Python và thư viện
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt

# 2. (Tùy chọn) Tạo .env từ mẫu
cp .env.example .env

# 3. Build file Telegram Video Downloader.app
./build.sh
```

## Hướng dẫn sử dụng lần đầu
1. Double-click **`Telegram Video Downloader.app`**.
2. Bấm vào nút **Cài đặt Telegram** ở góc trên phải:
   - Lấy **`API_ID`** và **`API_HASH`** miễn phí tại https://my.telegram.org → **API development tools**.
   - Dán vào 2 ô tương ứng → bấm **Lưu cấu hình**.
3. Nhập số điện thoại Telegram kèm mã quốc gia (ví dụ `+84912345678`) → bấm **Gửi mã OTP**.
4. Nhập **Mã OTP** (và **Mật khẩu 2FA** nếu tài khoản bật xác minh 2 bước) → bấm **Xác nhận đăng nhập**.
5. Dán link video Telegram (mỗi dòng 1 link) → bấm **Thêm vào hàng chờ** (hoặc **Tải ngay**).
6. Tải xong, bấm **AirDrop** để gửi thẳng sang iPhone, hoặc **Xem** / **Finder**.

> **Mẹo:** Đóng cửa sổ sẽ ẩn app xuống **Menu Bar** để dùng nhanh. Nhấn **`Cmd+Q`** hoặc chọn **Thoát** trên Menu Bar để tắt hẳn.

## Bảo mật & Quyền riêng tư
- Các file nhạy cảm và dữ liệu cá nhân đã được chặn hoàn toàn trong `.gitignore`:
  - `.env`, `.env.*` (trừ `.env.example`)
  - `*.session`, `*.session-*`
  - `queue_backup.json`, `*_backup.txt`, `downloads/`
  - `.venv/`, `*.app/`, `__pycache__/`, `*.log`, `*.pid`
- App tự động khóa quyền `chmod 600` cho `.env`, `*.session` và `queue_backup.json` để chỉ tài khoản macOS của bạn đọc/ghi được.
- **Tuyệt đối không chia sẻ file `*.session`**. Để thu hồi quyền bất kỳ lúc nào: bấm **Đăng xuất** trong app hoặc vào Telegram → **Settings → Devices → Terminate Session**.
