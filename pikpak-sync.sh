#!/usr/bin/env bash
# pikpak-sync.sh
# Quét một thư mục local theo chu kỳ và đồng bộ lên PikPak bằng rclone.
# Chạy được trên cả Linux (Dell laptop) và Termux (Android).
#
# Cách dùng:
#   1. Cài rclone và cấu hình remote tên "pikpak" (xem README.md đi kèm).
#   2. Sửa các biến trong pikpak-sync.conf (hoặc export env var trước khi chạy).
#   3. Chạy: ./pikpak-sync.sh
#
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF_FILE="${CONF_FILE:-$SCRIPT_DIR/pikpak-sync.conf}"

# ==== Nạp cấu hình ====
if [ -f "$CONF_FILE" ]; then
  # shellcheck disable=SC1090
  source "$CONF_FILE"
fi

LOCAL_DIR="${LOCAL_DIR:-$HOME/downloads}"
REMOTE_NAME="${REMOTE_NAME:-pikpak}"
REMOTE_DIR="${REMOTE_DIR:-Backup}"
INTERVAL_SECONDS="${INTERVAL_SECONDS:-900}"      # mặc định 15 phút/lần
MODE="${MODE:-copy}"                             # copy = giữ file local, move = xoá local sau khi upload xong
MAX_RETRIES="${MAX_RETRIES:-5}"
RETRY_DELAY_SECONDS="${RETRY_DELAY_SECONDS:-30}"
TRANSFERS="${TRANSFERS:-2}"
LOG_DIR="${LOG_DIR:-$SCRIPT_DIR/logs}"
KEEP_LOG_RUNS="${KEEP_LOG_RUNS:-20}"              # số file log rclone gần nhất được giữ lại
EXCLUDE_PATTERNS="${EXCLUDE_PATTERNS:-*.tmp,*.part,*.crdownload}"

mkdir -p "$LOG_DIR"
MAIN_LOG="$LOG_DIR/sync.log"

log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$MAIN_LOG"
}

rotate_logs() {
  # Giữ lại KEEP_LOG_RUNS file log rclone_*.log gần nhất, xoá bớt cái cũ
  local count
  count=$(ls -1 "$LOG_DIR"/rclone_*.log 2>/dev/null | wc -l)
  if [ "$count" -gt "$KEEP_LOG_RUNS" ]; then
    ls -1t "$LOG_DIR"/rclone_*.log | tail -n +"$((KEEP_LOG_RUNS + 1))" | xargs -r rm -f
  fi
}

check_requirements() {
  if ! command -v rclone >/dev/null 2>&1; then
    log "LỖI: chưa cài rclone. Xem README.md để cài đặt."
    exit 1
  fi
  if ! rclone listremotes | grep -q "^${REMOTE_NAME}:$"; then
    log "LỖI: remote '${REMOTE_NAME}' chưa được cấu hình trong rclone. Chạy 'rclone config' trước."
    exit 1
  fi
  mkdir -p "$LOCAL_DIR"
}

build_exclude_args() {
  local args=()
  IFS=',' read -ra patterns <<< "$EXCLUDE_PATTERNS"
  for p in "${patterns[@]}"; do
    args+=(--exclude "$p")
  done
  echo "${args[@]}"
}

sync_once() {
  local ts logfile attempt
  ts=$(date '+%Y%m%d_%H%M%S')
  logfile="$LOG_DIR/rclone_$ts.log"
  attempt=1

  log "Bắt đầu đồng bộ: $LOCAL_DIR -> $REMOTE_NAME:$REMOTE_DIR (mode=$MODE)"

  # shellcheck disable=SC2207
  local exclude_args=($(build_exclude_args))

  while [ "$attempt" -le "$MAX_RETRIES" ]; do
    if rclone "$MODE" "$LOCAL_DIR" "$REMOTE_NAME:$REMOTE_DIR" \
        "${exclude_args[@]}" \
        --create-empty-src-dirs \
        --checksum \
        --transfers="$TRANSFERS" \
        --retries=3 \
        --low-level-retries=10 \
        --log-file="$logfile" \
        --log-level=INFO \
        -P; then
      log "Đồng bộ THÀNH CÔNG (lần thử $attempt). Log: $logfile"
      rotate_logs
      return 0
    else
      log "Lỗi ở lần thử $attempt/$MAX_RETRIES. Xem $logfile. Thử lại sau ${RETRY_DELAY_SECONDS}s..."
      attempt=$((attempt + 1))
      sleep "$RETRY_DELAY_SECONDS"
    fi
  done

  log "THẤT BẠI sau $MAX_RETRIES lần thử. Sẽ thử lại ở chu kỳ quét kế tiếp."
  rotate_logs
  return 1
}

trap 'log "Nhận tín hiệu dừng, thoát pikpak-sync."; exit 0' SIGINT SIGTERM

check_requirements
log "=== Khởi động pikpak-sync (chu kỳ mỗi ${INTERVAL_SECONDS}s, thư mục: $LOCAL_DIR) ==="

while true; do
  sync_once || true
  log "Ngủ ${INTERVAL_SECONDS}s trước khi quét lại..."
  sleep "$INTERVAL_SECONDS"
done
