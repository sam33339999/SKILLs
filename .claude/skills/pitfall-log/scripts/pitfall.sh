#!/bin/bash
# pitfall.sh — 踩坑紀錄的結構管理器
# 原則（ADR-01）：模型填內容、腳本管結構。所有確定性操作在此，模型不手改索引與格式。
# 相容 bash 3.2（macOS 內建）。
set -euo pipefail

TODAY=$(date +%Y-%m-%d)
NOW_EPOCH=$(date +%s)

ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
PROJECT_STORE="$ROOT/docs/pitfalls"
GLOBAL_STORE="${PITFALLS_KB:-$HOME/pitfalls-kb}"
PROJECT_NAME=$(basename "$ROOT")
SKILL_DIR=$(cd "$(dirname "$0")/.." && pwd)

# ── 通用 ────────────────────────────────────────────────────────────

die()  { echo "錯誤: $*" >&2; exit 1; }

sed_i() { # 可攜的 in-place sed
  if sed --version >/dev/null 2>&1; then sed -i "$@"; else sed -i '' "$@"; fi
}

epoch_of() { # YYYY-MM-DD → epoch（失敗回 0）
  date -j -f "%Y-%m-%d" "$1" +%s 2>/dev/null || date -d "$1" +%s 2>/dev/null || echo 0
}

age_days() { # YYYY-MM-DD → 距今天數（無法解析回 99999）
  local e; e=$(epoch_of "$1")
  if [ "$e" -eq 0 ]; then echo 99999; else echo $(( (NOW_EPOCH - e) / 86400 )); fi
}

fm_get() { # fm_get <key> <file> — 讀 frontmatter 單一 key
  awk -v k="$1" '
    /^---$/ { n++; next }
    n==1 && index($0, k":")==1 {
      sub("^" k ":[ \t]*", ""); gsub(/^"|"$/, ""); print; exit
    }' "$2"
}

entries_in() { # 列出 store 內的紀錄檔（排除 INDEX、archive 與隱藏檔）
  local store="$1"
  [ -d "$store" ] || return 0
  # 注意：find 的 -name '*.md' 會匹配 .consolidation-report.md 這類 dotfile，必須排除
  find "$store" -maxdepth 1 -name '*.md' ! -name '.*' ! -name 'INDEX.md' ! -name 'README.md' 2>/dev/null | sort
}

find_entry() { # 依 id/slug 片段找檔案（先專案、後全域）
  local hit
  hit=$(entries_in "$PROJECT_STORE" | grep -F -- "$1" | head -1 || true)
  [ -n "$hit" ] || hit=$(entries_in "$GLOBAL_STORE" | grep -F -- "$1" | head -1 || true)
  [ -n "$hit" ] && echo "$hit"
}

raw_hits() { # 復發總次數
  awk '/^## Hits/{f=1;next} /^## /{f=0} f && /^- /' "$1" | wc -l | tr -d ' '
}

weighted_hits() { # 關注度（ADR-09：只推導不儲存）— 次數 × 時近性衰減
  local f="$1" total=0 d a w
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    a=$(age_days "$d")
    if   [ "$a" -le 30 ];  then w=3
    elif [ "$a" -le 90 ];  then w=2
    elif [ "$a" -le 365 ]; then w=1
    else w=0; fi
    total=$((total + w))
  done <<EOF
$(awk '/^## Hits/{f=1;next} /^## /{f=0} f && /^- /{print $2}' "$f")
EOF
  echo "$total"
}

# ── secret 掃描（ADR-13）────────────────────────────────────────────

SECRET_PATTERNS='sk-(ant-)?[A-Za-z0-9_-]{20,}
AKIA[0-9A-Z]{16}
ghp_[A-Za-z0-9]{36}
github_pat_[A-Za-z0-9_]{22,}
xox[baprs]-[A-Za-z0-9-]{10,}
Bearer [A-Za-z0-9._~+/-]{20,}
BEGIN [A-Z ]*PRIVATE KEY'

scan_secrets() { # 回傳 0=乾淨，1=有疑似機密
  local f="$1" dirty=0 p
  while IFS= read -r p; do
    if grep -nE -- "$p" "$f" | grep -v 'pattern-example' >/dev/null 2>&1; then
      echo "  ⛔ 疑似機密（pattern: ${p%% *}…）: $(grep -nE -- "$p" "$f" | head -1 | cut -d: -f1) 行" >&2
      dirty=1
    fi
  done <<EOF
$SECRET_PATTERNS
EOF
  return $dirty
}

# ── 子命令 ──────────────────────────────────────────────────────────

cmd_init() {
  mkdir -p "$PROJECT_STORE/archive"
  touch "$PROJECT_STORE/archive/.gitkeep"
  echo "已建立 $PROJECT_STORE"
}

cmd_init_global() {
  mkdir -p "$GLOBAL_STORE/archive"
  touch "$GLOBAL_STORE/archive/.gitkeep"
  if [ ! -d "$GLOBAL_STORE/.git" ]; then
    (cd "$GLOBAL_STORE" && git init -b main -q)
    printf 'INDEX.md\n.query-log\n.consolidation-report.md\n.DS_Store\n' > "$GLOBAL_STORE/.gitignore"
    printf '# pitfalls-kb\n\n跨專案坑庫（環境/SDK/工具鏈）。由 pitfall-log skill 管理，INDEX.md 為衍生檔案。\n' > "$GLOBAL_STORE/README.md"
    (cd "$GLOBAL_STORE" && git add -A && git commit -q -m "init: 全域坑庫")
  fi
  echo "已建立全域坑庫 $GLOBAL_STORE"
}

cmd_draft() { # 兩段式捕捉的第一段（ADR-11）：5 秒、一句話、之後夢遊補全
  local store="$PROJECT_STORE"
  if [ "${1:-}" = "--global" ]; then store="$GLOBAL_STORE"; shift; fi
  local text="${1:?用法: pitfall.sh draft [--global] \"一句話：症狀 + 解法\"}"
  mkdir -p "$store"
  local f="$store/$TODAY-draft-$(date +%H%M%S).md"
  cat > "$f" <<EOF
---
schema_version: 1
description: $text
tags: unsorted
status: draft
created: $TODAY
---

## Note
$text
（專案: $PROJECT_NAME — 夢遊時依 template 補全六節）
EOF
  echo "$f"
}

cmd_new() { # 完整紀錄：從 template 起檔
  local store="$PROJECT_STORE"
  if [ "${1:-}" = "--global" ]; then store="$GLOBAL_STORE"; shift; fi
  local slug="${1:?用法: pitfall.sh new [--global] <slug>}"
  mkdir -p "$store"
  local f="$store/$TODAY-$slug.md"
  [ -e "$f" ] && die "$f 已存在"
  sed "s/{{DATE}}/$TODAY/g" "$SKILL_DIR/templates/pitfall.md" > "$f"
  echo "$f"
}

cmd_hit() { # 復發記錄（§5.1）：追加時間戳＋專案＋脈絡，並更新 verified_on
  local id="${1:?用法: pitfall.sh hit <id片段> [\"脈絡\"]}"
  local ctx="${2:-復發}"
  local f; f=$(find_entry "$id") || die "找不到符合 '$id' 的紀錄"
  grep -q '^## Hits' "$f" || printf '\n## Hits\n' >> "$f"
  printf -- '- %s %s — %s\n' "$TODAY" "$PROJECT_NAME" "$ctx" >> "$f"
  grep -q '^verified_on:' "$f" && sed_i "s/^verified_on:.*/verified_on: $TODAY/" "$f"
  echo "已記錄復發: ${f}（累計 $(raw_hits "$f") 次；hits ≥ 3 時 consolidate 會產生制度化提案）"
}

cmd_search() { # 召回第二段：grep 原文；落空記 query log（§7 capture gap）
  local q="${*:?用法: pitfall.sh search <關鍵詞...>}"
  local found=0 f desc
  for f in $(entries_in "$PROJECT_STORE") $(entries_in "$GLOBAL_STORE") \
           $(find "$PROJECT_STORE/archive" "$GLOBAL_STORE/archive" -name '*.md' 2>/dev/null || true); do
    if grep -qil -- "$q" "$f" 2>/dev/null; then
      desc=$(fm_get description "$f")
      echo "$f"
      echo "  ($(fm_get status "$f")) $desc"
      found=1
    fi
  done
  if [ "$found" -eq 0 ]; then
    mkdir -p "$PROJECT_STORE"
    echo "$TODAY $q" >> "$PROJECT_STORE/.query-log"
    echo "無結果（已記入 query log 供 capture-gap 分析）。下一步：解掉後跑 pitfall.sh draft 記錄。"
    return 1
  fi
}

REQUIRED_KEYS="schema_version description tags status created"
FULL_KEYS="confidence verified_on"
FULL_SECTIONS="## Symptom|## Context|## Root cause|## Solution|## Dead ends|## Prevention"

validate_one() {
  local f="$1" bad=0 k st
  for k in $REQUIRED_KEYS; do
    [ -n "$(fm_get "$k" "$f")" ] || { echo "  ✗ 缺 frontmatter: $k" >&2; bad=1; }
  done
  st=$(fm_get status "$f")
  case "$st" in
    draft|active|fixed|stale|"") ;;
    *) echo "  ✗ status 非法值: ${st}（只允許 draft|active|fixed|stale）" >&2; bad=1 ;;
  esac
  if [ "$st" != "draft" ]; then
    for k in $FULL_KEYS; do
      [ -n "$(fm_get "$k" "$f")" ] || { echo "  ✗ 非 draft 需有: $k" >&2; bad=1; }
    done
    local sec; local IFS='|'
    for sec in $FULL_SECTIONS; do
      grep -q "^$sec" "$f" || { echo "  ✗ 缺章節: $sec" >&2; bad=1; }
    done
    unset IFS
    [ "$(fm_get status "$f")" = "fixed" ] && [ -z "$(fm_get fixed_in "$f")" ] \
      && { echo "  ✗ status: fixed 需填 fixed_in" >&2; bad=1; }
  fi
  # 佔位符未填檢查：template 的 <...> 還留著就不算填完
  # <5.2 這類版本範圍合法，只攔 < 後接非數字/= 的佔位文字
  if grep -qE '^(description|tags|affects_package|affects_versions):[ ]*"?<[^0-9=]' "$f"; then
    echo "  ✗ template 佔位符（<...>）未填" >&2; bad=1
  fi
  scan_secrets "$f" || bad=1
  return $bad
}

cmd_validate() {
  local target="${1:-}" f total=0 bad=0
  if [ -n "$target" ]; then
    f=$(find_entry "$target") || die "找不到 $target"
    echo "檢查 $f"
    validate_one "$f" || { echo "→ 修正後重跑 validate"; exit 1; }
    echo "✓ 通過"
    return 0
  fi
  for f in $(entries_in "$PROJECT_STORE") $(entries_in "$GLOBAL_STORE"); do
    total=$((total+1))
    if ! validate_one "$f" >/dev/null 2>&1; then
      echo "✗ $f"
      validate_one "$f" || true
      bad=$((bad+1))
    fi
  done
  echo "檢查 $total 筆，$bad 筆有問題"
  [ "$bad" -eq 0 ]
}

index_line() { # 單筆的 INDEX 行：狀態與版本內嵌，常可不開檔即排除（§3.1）
  local f="$1" base st pkg ver extra=""
  base=$(basename "$f" .md)
  st=$(fm_get status "$f")
  pkg=$(fm_get affects_package "$f")
  ver=$(fm_get affects_versions "$f")
  [ "$st" = "fixed" ] && st="fixed@$(fm_get fixed_in "$f")"
  [ -n "$pkg" ] && extra=", $pkg $ver"
  printf -- '- **[[%s]]** (%s%s) — %s\n' "$base" "$st" "$extra" "$(fm_get description "$f")"
}

build_index() { # PageIndex 式層級樹（ADR-08）：🔥 高復發區 + 依首 tag 分組
  local store="$1" f w tag prev="" tmp
  [ -d "$store" ] || return 0
  tmp=$(mktemp)
  {
    echo "# INDEX（衍生檔案，禁止手改；pitfall.sh reindex 重生成 @ ${TODAY}）"
    echo
    local hot=""
    for f in $(entries_in "$store"); do
      w=$(weighted_hits "$f")
      [ "$w" -ge 3 ] && hot="$hot$(index_line "$f" | sed "s/^-/- 🔥[w=$w]/")
"
    done
    if [ -n "$hot" ]; then
      echo "## 🔥 高復發"
      printf '%s\n' "$hot"
    fi
    for f in $(entries_in "$store"); do
      tag=$(fm_get tags "$f" | cut -d, -f1 | tr -d ' ')
      printf '%s\t%s\n' "${tag:-unsorted}" "$(index_line "$f")"
    done | sort | while IFS="$(printf '\t')" read -r tag line; do
      if [ "$tag" != "$prev" ]; then echo; echo "## $tag"; prev="$tag"; fi
      printf '%s\n' "$line"
    done
  } > "$tmp"
  mv "$tmp" "$store/INDEX.md"
  echo "已重生成 $store/INDEX.md（$(entries_in "$store" | wc -l | tr -d ' ') 筆）"
}

cmd_reindex() {
  build_index "$PROJECT_STORE"
  build_index "$GLOBAL_STORE"
}

cmd_archive() { # 歸檔不是刪除（§5.2）：INDEX 不列、grep 仍可達
  local id="${1:?用法: pitfall.sh archive <id片段>}"
  local f; f=$(find_entry "$id") || die "找不到 $id"
  local store; store=$(dirname "$f")
  mkdir -p "$store/archive"
  if git -C "$store" rev-parse >/dev/null 2>&1; then
    git -C "$store" mv "$f" "$store/archive/" 2>/dev/null || mv "$f" "$store/archive/"
  else
    mv "$f" "$store/archive/"
  fi
  echo "已歸檔 → $store/archive/$(basename "$f")"
}

consolidate_store() { # 夢遊 Phase A（§5.2）：純掃描、零判斷，產出 worklist
  local store="$1" label="$2" f st vo age hits last_hit
  [ -d "$store" ] || return 0
  echo "### [$label] drafts 待升格"
  for f in $(entries_in "$store"); do
    [ "$(fm_get status "$f")" = "draft" ] && echo "- $f"
  done
  echo
  echo "### [$label] 過期待驗證（active 且 verified_on > 180 天）"
  for f in $(entries_in "$store"); do
    st=$(fm_get status "$f"); vo=$(fm_get verified_on "$f")
    [ "$st" = "active" ] || continue
    age=$(age_days "${vo:-1970-01-01}")
    [ "$age" -gt 180 ] && echo "- ${f}（verified_on: ${vo:-無}, $age 天前）"
  done
  echo
  echo "### [$label] 歸檔候選（fixed 且最近 180 天零 hits）"
  for f in $(entries_in "$store"); do
    [ "$(fm_get status "$f")" = "fixed" ] || continue
    last_hit=$(awk '/^## Hits/{f=1;next} /^## /{f=0} f && /^- /{print $2}' "$f" | tail -1)
    age=$(age_days "${last_hit:-$(fm_get created "$f")}")
    [ "$age" -gt 180 ] && echo "- $f → pitfall.sh archive $(basename "$f" .md)"
  done
  echo
  echo "### [$label] 制度化提案候選（累計 hits ≥ 3 且尚未升級；ADR-10：僅提案，人審後 promote）"
  for f in $(entries_in "$store"); do
    hits=$(raw_hits "$f")
    [ "$hits" -ge 3 ] || continue
    # 已升級的不再提案（來源 wikilink 已在規則檔）
    if [ -f "$RULES" ] && grep -q "\[\[$(basename "$f" .md)\]\]" "$RULES"; then continue; fi
    echo "- ${f}（hits: ${hits}）→ 使用者批准後跑 pitfall.sh promote $(basename "$f" .md)"
  done
  echo
  echo "### [$label] 疑似重複（同 affects_package，人工確認合併；dead_ends 取聯集）"
  for f in $(entries_in "$store"); do
    local pkg; pkg=$(fm_get affects_package "$f")
    # 用 if 而非 && ：AND-list 落空會讓迴圈以非零收尾，在 set -e + pipefail 下引爆
    if [ -n "$pkg" ]; then printf '%s\t%s\n' "$pkg" "$f"; fi
  done | sort | awk -F'\t' '{c[$1]++; l[$1]=l[$1] "\n  - " $2} END{for(p in c) if(c[p]>1) printf "- %s:%s\n", p, l[p]}'
  echo
}

cmd_consolidate() {
  mkdir -p "$PROJECT_STORE"
  local report="$PROJECT_STORE/.consolidation-report.md"
  {
    echo "# 夢遊 worklist（Phase A 掃描 @ ${TODAY}）"
    echo
    consolidate_store "$PROJECT_STORE" "專案"
    consolidate_store "$GLOBAL_STORE" "全域"
    echo "### 常駐規則降級候選（來源坑已 fixed/歸檔 → 提案 demote，人審後執行）"
    if [ -f "$RULES" ]; then
      grep '^- \[R-' "$RULES" | while IFS= read -r line; do
        slug=$(echo "$line" | sed -n 's/.*\[\[\([^]]*\)\]\].*/\1/p')
        [ -n "$slug" ] || continue
        src=$(find_entry "$slug" || true)
        if [ -z "$src" ]; then
          echo "- $(echo "$line" | grep -o '^\- \[R-[0-9]*\]') 來源 $slug 已歸檔 → 建議 demote"
        elif [ "$(fm_get status "$src")" = "fixed" ]; then
          echo "- $(echo "$line" | grep -o '^\- \[R-[0-9]*\]') 來源 $slug 已 fixed → 建議 demote"
        fi
      done
      echo "（目前預算: $(rule_count)/${RULE_BUDGET}）"
    else
      echo "（尚無規則檔）"
    fi
    echo
    echo "### capture gaps（召回落空的搜尋 — 解掉了卻沒記錄？）"
    if [ -f "$PROJECT_STORE/.query-log" ]; then sed 's/^/- /' "$PROJECT_STORE/.query-log"; else echo "（無）"; fi
    echo
    echo "---"
    echo "Phase B（模型逐項執行）：補全 drafts → 驗證過期項 → 執行歸檔 → 產出制度化提案（勿直接寫 CLAUDE.md）→ 合併重複。"
    echo "每完成一項跑 pitfall.sh validate <id>；全部完成跑 pitfall.sh reindex。"
  } > "$report"
  echo "$report"
}

RULES="$ROOT/docs/rules/PROMOTED.md"
RULE_BUDGET=15

rule_count() { # 注意：grep -c 零匹配時印 0 但 exit 1，不能接 || echo 0（會疊成兩行）
  if [ -f "$RULES" ]; then grep -c '^- \[R-' "$RULES" || true; else echo 0; fi
}

cmd_promote() { # 制度化（ADR-16）：規則寫進被 CLAUDE.md ref 的附件，憲法正文不動
  local id="${1:?用法: pitfall.sh promote <id片段>（需使用者批准後才執行 — ADR-10）}"
  local f; f=$(find_entry "$id") || die "找不到 $id"
  local slug; slug=$(basename "$f" .md)
  mkdir -p "$(dirname "$RULES")"
  if [ ! -f "$RULES" ]; then
    cat > "$RULES" <<'EOF'
# 常駐規則（script 管理：pitfall.sh promote / demote。禁止手改）
EOF
  fi
  grep -q "\[\[$slug\]\]" "$RULES" && die "$slug 已升級過（$(grep "\[\[$slug\]\]" "$RULES")）"
  local n; n=$(rule_count)
  [ "$n" -ge "$RULE_BUDGET" ] && die "規則預算已滿（$n/${RULE_BUDGET}）——先 demote 一條再升級（熱升冷降要對稱）"
  local prevention
  prevention=$(awk '/^## Prevention/{p=1;next} /^## /{p=0} p && NF {print; exit}' "$f")
  [ -n "$prevention" ] || die "$slug 的 ## Prevention 節是空的，先補一行規則"
  local max=0 i
  for i in $(grep -o '^- \[R-[0-9]*' "$RULES" | grep -o '[0-9]*$'); do
    [ "$i" -gt "$max" ] && max=$i
  done
  local rid; rid=$(printf 'R-%02d' $((max + 1)))
  printf -- '- [%s] %s（來源: [[%s]], %s, hits: %s）\n' "$rid" "$prevention" "$slug" "$TODAY" "$(raw_hits "$f")" >> "$RULES"
  echo "已升級為 ${rid}（$((n + 1))/${RULE_BUDGET}）: $prevention"
  echo "反悔可 pitfall.sh demote $rid"
}

cmd_demote() { # 降級：規則退場，知識仍在坑庫
  local rid="${1:?用法: pitfall.sh demote <R-xx>}"
  [ -f "$RULES" ] || die "尚無規則檔"
  grep -q "^- \[$rid\]" "$RULES" || die "找不到規則 $rid"
  echo "降級: $(grep "^- \[$rid\]" "$RULES")"
  sed_i "/^- \[$rid\]/d" "$RULES"
  echo "完成（$(rule_count)/${RULE_BUDGET}）。對應的坑仍在坑庫可召回。"
}

cmd_rules() { # 現況一覽
  echo "規則預算: $(rule_count)/${RULE_BUDGET}（檔案: ${RULES}）"
  [ -f "$RULES" ] && grep '^- \[R-' "$RULES" || echo "（尚無規則）"
}

# ── 進入點 ──────────────────────────────────────────────────────────

case "${1:-}" in
  init)        shift; cmd_init "$@" ;;
  init-global) shift; cmd_init_global "$@" ;;
  draft)       shift; cmd_draft "$@" ;;
  new)         shift; cmd_new "$@" ;;
  hit)         shift; cmd_hit "$@" ;;
  search)      shift; cmd_search "$@" ;;
  validate)    shift; cmd_validate "${1:-}" ;;
  reindex)     shift; cmd_reindex "$@" ;;
  archive)     shift; cmd_archive "$@" ;;
  consolidate) shift; cmd_consolidate "$@" ;;
  promote)     shift; cmd_promote "$@" ;;
  demote)      shift; cmd_demote "$@" ;;
  rules)       shift; cmd_rules "$@" ;;
  *)
    cat <<'EOF'
用法: pitfall.sh <命令>
  init                          建立專案坑庫 docs/pitfalls/
  init-global                   建立全域坑庫 ~/pitfalls-kb/（獨立 git repo）
  draft [--global] "一句話"      5 秒快速捕捉（status: draft，夢遊補全）
  new [--global] <slug>         從 template 建完整紀錄
  hit <id> ["脈絡"]             記錄復發＋更新 verified_on
  search <關鍵詞>               兩層 grep 召回；落空自動記 query log
  validate [id]                 欄位齊全性 + secret 掃描
  reindex                       重生成兩層 INDEX.md（層級樹 + 🔥高復發）
  archive <id>                  移入 archive/（INDEX 不列、grep 仍可達）
  consolidate                   夢遊 Phase A：產出 worklist 報告
  promote <id>                  升級 Prevention 進常駐規則檔（需使用者批准；預算 15）
  demote <R-xx>                 規則降級退場（坑仍在庫）
  rules                         規則預算現況
EOF
    exit 1 ;;
esac
