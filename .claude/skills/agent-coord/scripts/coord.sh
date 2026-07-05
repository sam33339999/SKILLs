#!/bin/bash
# coord.sh — 多 agent 協調層（黑板＋信箱，ADR-06）
# 存放於 git 共用目錄：全 worktree 可見、永不進版控、永不 merge。
# 併發安全全在此腳本內（mkdir 原子鎖、一檔一寫者、O_APPEND 單行）。
# 相容 bash 3.2；含 CJK 字串，變數展開一律 ${var}（見 pitfalls-kb: bash-multibyte-varname）。
set -euo pipefail

NOW=$(date +%Y-%m-%dT%H:%M:%S)
NOW_EPOCH=$(date +%s)
STALE_SECONDS=$((15 * 60))   # heartbeat 超過 15 分鐘視為 stale（初始猜測，見設計 §9）

COMMON=$(git rev-parse --git-common-dir 2>/dev/null) || { echo "錯誤: 不在 git repo 內" >&2; exit 1; }
COMMON=$(cd "$COMMON" && pwd)
COORD="$COMMON/agent-coord"
GITDIR=$(git rev-parse --git-dir)           # 各 worktree 私有，存本 agent 身分
ROOT=$(git rev-parse --show-toplevel)
# 不能用 rev-parse --abbrev-ref（unborn branch 時 stdout 印 HEAD 又失敗，fallback 疊成兩行）
BRANCH=$(git branch --show-current 2>/dev/null | head -1)
[ -n "$BRANCH" ] || BRANCH="-"
WT_NAME=$(basename "$ROOT")

die() { echo "錯誤: $*" >&2; exit 1; }

agent_id() { # 每 worktree 一個持久身分（一檔一寫者的基礎）
  local idf="$GITDIR/agent-coord-id"
  if [ ! -f "$idf" ]; then
    echo "$WT_NAME-$(date +%s | tail -c 5)$RANDOM" | tr -cd 'a-zA-Z0-9._-\n' > "$idf"
  fi
  cat "$idf"
}

card_path() { echo "$COORD/agents/$(agent_id).json"; }

json_get() { # json_get <key> <file> — 扁平 JSON 單 key（無 jq 依賴）
  sed -n "s/.*\"$1\": *\"\{0,1\}\([^\",}]*\)\"\{0,1\}[,}].*/\1/p" "$2" | head -1
}

write_card() { # 名片整檔重寫（唯一寫者是本 agent，安全）
  local task="${1:-$(current_task)}"
  mkdir -p "$COORD/agents" "$COORD/inbox/$(agent_id)"
  printf '{"id": "%s", "worktree": "%s", "branch": "%s", "task": "%s", "heartbeat": %s, "heartbeat_at": "%s"}\n' \
    "$(agent_id)" "$WT_NAME" "$BRANCH" "$task" "$NOW_EPOCH" "$NOW" > "$(card_path)"
}

current_task() {
  [ -f "$(card_path)" ] && json_get task "$(card_path)" || echo ""
}

emit() { # 全局事件流：O_APPEND 單行寫入
  mkdir -p "$COORD"
  printf '{"ts": "%s", "agent": "%s", "event": "%s", "detail": "%s"}\n' \
    "$NOW" "$(agent_id)" "$1" "$(echo "${2:-}" | tr '"' "'")" >> "$COORD/events.jsonl"
}

hb_age() { # 名片 heartbeat 距今秒數
  local hb; hb=$(json_get heartbeat "$1")
  case "$hb" in ''|*[!0-9]*) echo 999999 ;; *) echo $((NOW_EPOCH - hb)) ;; esac
}

# ── 子命令 ──────────────────────────────────────────────────────────

cmd_register() {
  write_card ""
  emit register "$BRANCH"
  [ "${1:-}" = "--quiet" ] || echo "已登記: $(agent_id) (worktree: $WT_NAME, branch: $BRANCH)"
}

cmd_status() { # 黑板總覽：ReAct 每輪 reasoning 前的召回點
  mkdir -p "$COORD/agents" "$COORD/board"
  echo "== 活躍 agent =="
  local c age mark
  for c in "$COORD/agents"/*.json; do
    [ -e "$c" ] || continue
    age=$(hb_age "$c")
    mark=""
    [ "$age" -gt "$STALE_SECONDS" ] && mark=" ⚠️stale($((age/60))m 無心跳，其 claim 可搶)"
    echo "- $(json_get id "$c") [${BRANCH:+wt:}$(json_get worktree "$c") br:$(json_get branch "$c")] task:$(json_get task "$c" | sed 's/^$/-/')${mark}"
  done
  echo
  echo "== 任務認領 =="
  local l
  for l in "$COORD/board"/*.lock; do
    [ -e "$l" ] || continue
    echo "- $(basename "$l" .lock) ← $(json_get agent "$l/claim.json") @ $(json_get at "$l/claim.json")"
  done
  echo
  echo "== 最近事件（後 10 筆）=="
  [ -f "$COORD/events.jsonl" ] && tail -10 "$COORD/events.jsonl" || echo "（無）"
  local inbox_n
  inbox_n=$(find "$COORD/inbox/$(agent_id)" -name '*.json' 2>/dev/null | wc -l | tr -d ' ')
  [ "$inbox_n" -gt 0 ] && echo "" && echo "📬 你有 $inbox_n 封未讀 → coord.sh inbox"
  # 順手更新自己的 heartbeat
  [ -f "$(card_path)" ] && write_card >/dev/null 2>&1 || true
}

cmd_claim() { # mkdir 原子性 = 鎖；失敗訊息內嵌下一步（ADR-07 回饋兜底）
  local task="${1:?用法: coord.sh claim <T-xxx>}"
  [ -f "$(card_path)" ] || cmd_register --quiet
  mkdir -p "$COORD/board"
  local lock="$COORD/board/$task.lock"
  if mkdir "$lock" 2>/dev/null; then
    printf '{"agent": "%s", "task": "%s", "at": "%s"}\n' "$(agent_id)" "$task" "$NOW" > "$lock/claim.json"
    write_card "$task"
    emit claim "$task"
    echo "已認領 $task"
    return 0
  fi
  # 已被認領：查持有者是否 stale
  local holder holder_card age
  holder=$(json_get agent "$lock/claim.json" 2>/dev/null || echo "?")
  holder_card="$COORD/agents/$holder.json"
  if [ -f "$holder_card" ]; then
    age=$(hb_age "$holder_card")
    if [ "$age" -gt "$STALE_SECONDS" ]; then
      rm -rf "$lock"
      if mkdir "$lock" 2>/dev/null; then
        printf '{"agent": "%s", "task": "%s", "at": "%s"}\n' "$(agent_id)" "$task" "$NOW" > "$lock/claim.json"
        write_card "$task"
        emit takeover "$task from stale $holder"
        echo "已接管 ${task}（原持有者 $holder 心跳停止 $((age/60)) 分鐘）"
        return 0
      fi
    fi
  fi
  die "$task 已被 $holder 認領。先跑 coord.sh status 看全局，或選其他任務；確有需要可 coord.sh send $holder \"...\" 協調"
}

cmd_post() { # 進度廣播 + heartbeat
  local msg="${1:?用法: coord.sh post \"進度一句話\"}"
  [ -f "$(card_path)" ] || cmd_register --quiet
  emit post "$msg"
  write_card >/dev/null
  echo "已廣播"
}

cmd_send() { # 定向信箱：一訊息一檔，檔名時間戳+PID 防撞
  local to="${1:?用法: coord.sh send <agent-id> \"訊息\"}"
  local msg="${2:?缺訊息}"
  [ -d "$COORD/inbox/$to" ] || die "找不到 agent '$to'（coord.sh status 看名單）"
  printf '{"from": "%s", "at": "%s", "msg": "%s"}\n' "$(agent_id)" "$NOW" "$(echo "$msg" | tr '"' "'")" \
    > "$COORD/inbox/$to/$(date +%s)-$$.json"
  emit send "to $to"
  echo "已投遞給 $to"
}

cmd_inbox() { # 讀自己的信箱，讀過移入 read/
  local dir="$COORD/inbox/$(agent_id)" f n=0
  mkdir -p "$dir/read"
  for f in "$dir"/*.json; do
    [ -e "$f" ] || continue
    cat "$f"
    mv "$f" "$dir/read/"
    n=$((n+1))
  done
  [ "$n" -eq 0 ] && echo "（信箱空）" || echo "（$n 封已標讀）"
}

cmd_done() { # 釋放 + 沖回長期記憶（工作記憶→git 的轉寫點，§2.1）
  local task="${1:?用法: coord.sh done <T-xxx> [\"摘要\"]}"
  local summary="${2:-完成}"
  local lock="$COORD/board/$task.lock"
  if [ -d "$lock" ]; then
    local holder; holder=$(json_get agent "$lock/claim.json" 2>/dev/null || echo "?")
    [ "$holder" = "$(agent_id)" ] || die "$task 的持有者是 ${holder}，不是你"
    rm -rf "$lock"
  fi
  write_card ""
  emit done "$task: $summary"
  # 沖回 progress-track（有任務檔才沖）
  local track="$ROOT/.claude/skills/progress-track/scripts/track.sh"
  if [ -x "$track" ] && ls "$ROOT/docs/progress/tasks/"*"$task"* >/dev/null 2>&1; then
    bash "$track" update "$task" done "$summary" || true
  fi
  echo "已完成並釋放 $task"
}

cmd_release() { # 只釋放不標完成（改做別的任務時用）
  local task="${1:?用法: coord.sh release <T-xxx>}"
  local lock="$COORD/board/$task.lock"
  [ -d "$lock" ] || die "$task 沒有被認領"
  local holder; holder=$(json_get agent "$lock/claim.json" 2>/dev/null || echo "?")
  [ "$holder" = "$(agent_id)" ] || die "$task 的持有者是 ${holder}，不是你"
  rm -rf "$lock"
  write_card ""
  emit release "$task"
  echo "已釋放 $task"
}

case "${1:-}" in
  register) shift; cmd_register "$@" ;;
  status)   shift; cmd_status "$@" ;;
  claim)    shift; cmd_claim "$@" ;;
  post)     shift; cmd_post "$@" ;;
  send)     shift; cmd_send "$@" ;;
  inbox)    shift; cmd_inbox "$@" ;;
  done)     shift; cmd_done "$@" ;;
  release)  shift; cmd_release "$@" ;;
  *)
    cat <<'EOF'
用法: coord.sh <命令>   （黑板＋信箱；資料在 .git/agent-coord/，不進版控）
  register [--quiet]      登記名片（SessionStart hook 會自動跑）
  status                  全局黑板：活躍 agent / 認領 / 近期事件 / 未讀數
  claim <T-xxx>           原子認領任務；持有者 stale 逾 15 分鐘可接管
  post "進度一句話"       廣播事件 + 更新心跳
  send <agent> "訊息"     定向投遞
  inbox                   收信（讀過自動歸檔）
  done <T-xxx> ["摘要"]   釋放 + 沖回 docs/progress 任務檔
  release <T-xxx>         只釋放不標完成
EOF
    exit 1 ;;
esac
