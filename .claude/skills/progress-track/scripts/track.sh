#!/bin/bash
# track.sh — 進度追蹤的結構管理器
# 原則（ADR-05）：狀態走 append-only 事件日誌，frontmatter 零覆寫；ROADMAP 為衍生檔案（ADR-04）。
# 相容 bash 3.2（macOS 內建）。
set -euo pipefail

TODAY=$(date +%Y-%m-%d)
NOW=$(date +%Y-%m-%dT%H:%M)

ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
TASKS_DIR="$ROOT/docs/progress/tasks"
ROADMAP="$ROOT/docs/progress/ROADMAP.md"
SKILL_DIR=$(cd "$(dirname "$0")/.." && pwd)
# 注意：不能用 rev-parse --abbrev-ref（unborn branch 時 stdout 印 HEAD 又失敗，fallback 疊成兩行）
WORKTREE=$(git branch --show-current 2>/dev/null | head -1)
[ -n "$WORKTREE" ] || WORKTREE="-"

die() { echo "錯誤: $*" >&2; exit 1; }

fm_get() {
  awk -v k="$1" '
    /^---$/ { n++; next }
    n==1 && index($0, k":")==1 {
      sub("^" k ":[ \t]*", ""); gsub(/^"|"$/, ""); print; exit
    }' "$2"
}

task_files() {
  [ -d "$TASKS_DIR" ] || return 0
  find "$TASKS_DIR" -maxdepth 1 -name 'T-*.md' | sort
}

task_file() { # 依 id 找檔
  local hit
  hit=$(task_files | grep -F -- "$1" | head -1 || true)
  [ -n "$hit" ] && echo "$hit"
}

last_event() { # 最後一筆狀態事件行
  awk '/^## Status log/{f=1;next} /^## /{f=0} f && /^- /{line=$0} END{print line}' "$1"
}

current_status() { # 由事件日誌推導（不存欄位）
  local line st
  line=$(last_event "$1")
  [ -n "$line" ] || { echo "todo"; return; }
  # 行格式: - 2026-07-05T10:00 todo→doing (wt: main) — reason
  st=$(echo "$line" | awk '{print $3}' | awk -F'→' '{print $NF}')
  echo "${st:-todo}"
}

last_update() {
  local line
  line=$(last_event "$1")
  [ -n "$line" ] && echo "$line" | awk '{print $2}' || fm_get created "$1"
}

# ── 子命令 ──────────────────────────────────────────────────────────

cmd_init() {
  mkdir -p "$TASKS_DIR"
  echo "已建立 $TASKS_DIR"
}

cmd_add() {
  local title="${1:?用法: track.sh add \"標題\" [--blocked-by T-xxx]}"
  local blocked_by=""
  [ "${2:-}" = "--blocked-by" ] && blocked_by="${3:?--blocked-by 需要任務 id}"
  mkdir -p "$TASKS_DIR"
  # 下一個編號：取現有最大值 +1（腳本管編號，模型不自創 — ADR-01）
  local max=0 f n
  for f in $(task_files); do
    n=$(basename "$f" | sed 's/^T-0*\([0-9]*\).*/\1/')
    [ "$n" -gt "$max" ] 2>/dev/null && max=$n
  done
  local id; id=$(printf 'T-%03d' $((max + 1)))
  local slug; slug=$(echo "$title" | tr 'A-Z' 'a-z' | sed 's/[^a-z0-9]/-/g; s/--*/-/g; s/^-//; s/-$//' | cut -c1-40)
  local file="$TASKS_DIR/$id${slug:+-$slug}.md"
  sed -e "s/{{ID}}/$id/g" -e "s/{{TITLE}}/$(echo "$title" | sed 's/[&/\]/\\&/g')/g" \
      -e "s/{{DATE}}/$TODAY/g" -e "s/{{NOW}}/$NOW/g" -e "s/{{WT}}/$WORKTREE/g" \
      -e "s/{{BLOCKED_BY}}/$blocked_by/g" \
      "$SKILL_DIR/templates/task.md" > "$file"
  echo "$file"
}

cmd_update() { # append-only：新事件一行，永不覆寫（ADR-05）
  local id="${1:?用法: track.sh update <T-xxx> <todo|doing|done|blocked> \"原因\"}"
  local new="${2:?缺新狀態}"
  local reason="${3:?缺原因——事件行必附 reason，這是思考鏈落地處}"
  case "$new" in todo|doing|done|blocked) ;; *) die "狀態非法: ${new}（todo|doing|done|blocked）";; esac
  local f; f=$(task_file "$id") || die "找不到任務 $id"
  local old; old=$(current_status "$f")
  [ "$old" = "$new" ] && die "任務已是 $new"
  printf -- '- %s %s→%s (wt: %s) — %s\n' "$NOW" "$old" "$new" "$WORKTREE" "$reason" >> "$f"
  echo "$id: $old → ${new}（記於 ${f}）"
}

cmd_status() {
  local id="${1:?用法: track.sh status <T-xxx>}"
  local f; f=$(task_file "$id") || die "找不到任務 $id"
  echo "$(fm_get id "$f")  $(current_status "$f")  $(fm_get title "$f")"
  last_event "$f"
}

cmd_validate() {
  local f bad=0 total=0 k
  for f in $(task_files); do
    total=$((total+1))
    for k in schema_version id title created; do
      [ -n "$(fm_get "$k" "$f")" ] || { echo "✗ $f 缺 frontmatter: $k"; bad=$((bad+1)); }
    done
    grep -q '^## Status log' "$f" || { echo "✗ $f 缺 ## Status log 節"; bad=$((bad+1)); }
  done
  echo "檢查 $total 筆，$bad 個問題"
  [ "$bad" -eq 0 ]
}

cmd_report() { # ROADMAP 由此生成（ADR-04：gitignore、禁止手改）
  mkdir -p "$(dirname "$ROADMAP")"
  local tmp; tmp=$(mktemp)
  {
    echo "# ROADMAP（衍生檔案，禁止手改；track.sh report 重生成 @ ${NOW}）"
    local st f line
    for st in doing blocked todo done; do
      echo
      echo "## $st"
      for f in $(task_files); do
        [ "$(current_status "$f")" = "$st" ] || continue
        line=$(last_event "$f")
        printf -- '- **%s** %s — %s\n' "$(fm_get id "$f")" "$(fm_get title "$f")" "${line:-（尚無事件）}"
        local bb; bb=$(fm_get blocked_by "$f")
        [ -n "$bb" ] && printf '  - blocked_by: %s\n' "$bb"
      done
    done
  } > "$tmp"
  mv "$tmp" "$ROADMAP"
  echo "已重生成 $ROADMAP"
}

case "${1:-}" in
  init)     shift; cmd_init "$@" ;;
  add)      shift; cmd_add "$@" ;;
  update)   shift; cmd_update "$@" ;;
  status)   shift; cmd_status "$@" ;;
  validate) shift; cmd_validate "$@" ;;
  report)   shift; cmd_report "$@" ;;
  *)
    cat <<'EOF'
用法: track.sh <命令>
  init                                建立 docs/progress/tasks/
  add "標題" [--blocked-by T-xxx]     新任務（腳本配號 T-00N）
  update <T-xxx> <狀態> "原因"        追加狀態事件（todo|doing|done|blocked；原因必填）
  status <T-xxx>                      查目前狀態（由事件日誌推導）
  validate                            欄位與結構檢查
  report                              重生成 ROADMAP.md
EOF
    exit 1 ;;
esac
