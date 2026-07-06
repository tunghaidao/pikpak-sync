# PikPak Sync — quét thư mục & tự động đồng bộ lên PikPak

Bộ này gồm:
- `pikpak-sync.sh` — script chạy nền, quét thư mục theo chu kỳ và đồng bộ lên PikPak qua `rclone`.
- `pikpak-sync.conf` — file cấu hình (thư mục, chu kỳ, chế độ copy/move...).

Dùng `rclone` (không tự gọi API PikPak trực tiếp) vì rclone có backend PikPak chính thức:
tự động resume khi đứt giữa chừng, upload theo chunk cho file lớn, kiểm tra checksum,
và retry có sẵn — ổn định hơn nhiều so với việc tự viết lại logic upload.

---

## 1. Cài rclone

### Trên Linux (Dell laptop, Arch-based như CachyOS/EndeavourOS)
```bash
sudo pacman -S rclone
```

### Trên Termux (Android)
```bash
pkg update && pkg install rclone
```

## 2. Cấu hình remote PikPak

Chạy trên cả hai máy (chỉ cần làm 1 lần mỗi máy):

```bash
rclone config
```

Làm theo các bước:
1. Chọn `n` (New remote)
2. Đặt tên: gõ `pikpak` (khớp với `REMOTE_NAME` trong file `.conf`)
3. Ở phần Storage, chọn loại `PikPak`
4. Nhập `user` = email PikPak của bạn
5. Nhập `pass` = mật khẩu PikPak (rclone sẽ tự mã hoá khi lưu vào config)
6. Bỏ qua phần "Edit advanced config" (chọn `n`)
7. Xác nhận lưu remote

Kiểm tra lại:
```bash
rclone listremotes
# phải thấy: pikpak:

rclone lsd pikpak:
# phải liệt kê được thư mục gốc trên PikPak của bạn
```

> Lưu ý: nếu PikPak yêu cầu captcha khi đăng nhập lần đầu, rclone sẽ báo lỗi và
> in ra hướng dẫn giải captcha qua trình duyệt — làm theo hướng dẫn đó một lần rồi thử lại.

## 3. Cấu hình script

Sửa file `pikpak-sync.conf`:
- `LOCAL_DIR`: thư mục cần theo dõi (ví dụ `$HOME/downloads`)
- `REMOTE_DIR`: thư mục đích trên PikPak
- `INTERVAL_SECONDS`: chu kỳ quét lại
- `MODE`: `copy` (giữ file local) hoặc `move` (xoá local sau khi upload xong)

## 4. Chạy thử

```bash
chmod +x pikpak-sync.sh
./pikpak-sync.sh
```

Log tổng quan: `logs/sync.log`
Log chi tiết từng lần đồng bộ: `logs/rclone_<timestamp>.log`

Nhấn `Ctrl+C` để dừng.

## 5. Chạy nền liên tục

### Trên Linux — dùng systemd (khuyên dùng)

Tạo file `~/.config/systemd/user/pikpak-sync.service`:

```ini
[Unit]
Description=PikPak folder sync
After=network-online.target

[Service]
Type=simple
WorkingDirectory=%h/pikpak-sync
ExecStart=%h/pikpak-sync/pikpak-sync.sh
Restart=on-failure
RestartSec=30

[Install]
WantedBy=default.target
```

Kích hoạt:
```bash
systemctl --user daemon-reload
systemctl --user enable --now pikpak-sync.service

# Xem log:
journalctl --user -u pikpak-sync.service -f
```

Để service tự chạy kể cả khi bạn chưa đăng nhập GUI:
```bash
loginctl enable-linger "$USER"
```

### Trên Termux

Termux sẽ bị Android tắt tiến trình nền nếu không giữ wake lock. Cách đơn giản nhất:

```bash
pkg install termux-services termux-api -y
termux-wake-lock
nohup ./pikpak-sync.sh > logs/nohup.out 2>&1 &
```

Để tự khởi động khi mở Termux:Boot (cài app **Termux:Boot** từ F-Droid), tạo file
`~/.termux/boot/start-pikpak-sync.sh`:

```bash
#!/data/data/com.termux/files/usr/bin/bash
termux-wake-lock
cd ~/pikpak-sync
nohup ./pikpak-sync.sh > logs/nohup.out 2>&1 &
```
Rồi `chmod +x ~/.termux/boot/start-pikpak-sync.sh`.

## 6. Kiểm tra file đã lên PikPak

```bash
rclone lsl pikpak:Backup
rclone size pikpak:Backup
```

## Ghi chú

- Script dùng `rclone copy`/`move` nên **không upload lại file không đổi** — rclone tự so
  sánh checksum/size với những gì đã có trên PikPak (workflow "tránh xử lý trùng").
- Nếu mạng rớt giữa chừng khi upload file lớn, `--low-level-retries` và cơ chế chunk của
  rclone sẽ tự nối lại phần dở trong cùng một lần chạy; nếu cả lượt sync thất bại, script
  sẽ tự retry theo `MAX_RETRIES`, và nếu vẫn thất bại thì đợi chu kỳ quét kế tiếp.
- Muốn xoá file local sau khi upload thành công: đổi `MODE="move"` trong file `.conf`.
