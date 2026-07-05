#!/bin/bash
# 三支 script 的自動化測試（§6：基礎設施自身要測試）
# 在隔離 sandbox 中跑，不碰真實 docs/ 與 ~/pitfalls-kb（PITFALLS_KB 指向 sandbox）。
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
SANDBOX=$(mktemp -d)
trap 'rm -rf "$SANDBOX"' EXIT

PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ✓ $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  ✗ $1"; }
check() { # check <描述> <命令...>
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}
check_fail() { # 預期失敗
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then bad "$desc"; else ok "$desc"; fi
}

# ── sandbox 專案 ──
cd "$SANDBOX"
git init -b main -q sandbox-proj
cd sandbox-proj
cp -R "$REPO_ROOT/.claude" .
export PITFALLS_KB="$SANDBOX/global-kb"
P=.claude/skills/pitfall-log/scripts/pitfall.sh
T=.claude/skills/progress-track/scripts/track.sh
C=.claude/skills/agent-coord/scripts/coord.sh

echo "== pitfall-log =="
check "init"        bash $P init
check "init-global" bash $P init-global
DRAFT=$(bash $P draft "測試草稿：某症狀 某解法")
check "draft 產檔"  test -f "$DRAFT"
check "draft 過 validate（draft 免六節）" bash $P validate "$(basename "$DRAFT" .md)"
cp "$REPO_ROOT/.claude/skills/pitfall-log/templates/example.md" docs/pitfalls/2026-01-01-example.md
check "完整紀錄過 validate" bash $P validate example
NEW=$(bash $P new --global test-slug)
check_fail "template 佔位符未填不過 validate" bash $P validate test-slug
rm -f "$NEW"
bash $P hit example "測試復發" >/dev/null
check "hit 追加成功" grep -q "測試復發" docs/pitfalls/2026-01-01-example.md
check "search 命中"  bash $P search "preserveSymlinks"
check_fail "search 落空回非零" bash $P search "絕不存在的詞xyzzy"
check "落空寫入 query log" grep -q "xyzzy" docs/pitfalls/.query-log
printf '\ntoken: Bearer abcdefghij1234567890XYZW\n' >> "$DRAFT"
check_fail "secret 掃描攔截 Bearer token" bash $P validate "$(basename "$DRAFT" .md)"
rm -f "$DRAFT"
check "reindex" bash $P reindex
check "INDEX 含分組" grep -q "^## runtime/vite" docs/pitfalls/INDEX.md
R=$(bash $P consolidate)
check "consolidate 產出報告" test -f "$R"
check "capture gap 進報告" grep -q "xyzzy" "$R"
echo "== promote / demote（ADR-16）=="
check "promote 寫入規則檔" bash $P promote example
check "規則檔含 R-01 與來源 wikilink" sh -c 'grep -q "^\- \[R-01\].*\[\[2026-01-01-example\]\]" docs/rules/PROMOTED.md'
check_fail "重複 promote 被拒" bash $P promote example
R2=$(bash $P consolidate)
check "來源 fixed → 出現降級候選" sh -c "grep -q 'R-01.*建議 demote' '$R2'"
check "demote 移除規則" bash $P demote R-01
check "demote 後規則檔無 R-01" sh -c '! grep -q "\[R-01\]" docs/rules/PROMOTED.md'
check_fail "demote 不存在的規則被拒" bash $P demote R-99
bash $P promote example >/dev/null   # 重新升級，測 archive 後仍可降級提案
bash $P archive example >/dev/null
check "archive 移檔" test -f docs/pitfalls/archive/2026-01-01-example.md
check "archive 後 search 仍可達" bash $P search "preserveSymlinks"
R3=$(bash $P consolidate)
check "來源歸檔 → 降級候選" sh -c "grep -q '已歸檔.*建議 demote' '$R3'"

echo "== progress-track =="
bash $T init >/dev/null
F1=$(bash $T add "第一個任務")
check "add 產檔且配號 T-001" test -f "$F1"
case "$F1" in *T-001*) ok "編號正確";; *) bad "編號正確";; esac
F2=$(bash $T add "第二個任務" --blocked-by T-001)
check "blocked_by 寫入" grep -q "blocked_by: T-001" "$F2"
check "update todo→doing" bash $T update T-001 doing "開工"
check_fail "update 缺 reason 被拒" bash $T update T-001 done
check_fail "update 非法狀態被拒" bash $T update T-001 flying "原因"
bash $T update T-001 done "收工" >/dev/null
STATUS=$(bash $T status T-001 | awk 'NR==1')   # 不用 head -1：pipefail 下會 SIGPIPE 141
case "$STATUS" in *done*) ok "狀態由事件日誌推導";; *) bad "狀態由事件日誌推導（got: ${STATUS}）";; esac
check "validate" bash $T validate
bash $T report >/dev/null
check "ROADMAP 生成且 done 分組正確" sh -c 'grep -A2 "^## done" docs/progress/ROADMAP.md | grep -q "T-001"'

echo "== agent-coord =="
check "register" bash $C register --quiet
check "claim"    bash $C claim T-001
check_fail "重複 claim 被拒" bash $C claim T-001
check "post"     bash $C post "進度測試"
ME=$(cat .git/agent-coord-id)
check "send 給自己" bash $C send "$ME" "測試訊息"
check "inbox 收到"  sh -c "bash $C inbox | grep -q '測試訊息'"
check "done 釋放並沖回任務檔" bash $C done T-001 "測試完成"
check "沖回後任務狀態為 done" sh -c "bash $T status T-001 | head -1 | grep -q done"
# 競態：兩進程同時 claim，恰一成功
rm -rf .git/agent-coord/board/T-777.lock
# 注意：子 shell 繼承 set -e，claim 失敗會中止在 echo $? 之前 → 用 && / || 寫法
(bash $C claim T-777 >/dev/null 2>&1 && echo 0 || echo 1) > "$SANDBOX/rc1" &
(bash $C claim T-777 >/dev/null 2>&1 && echo 0 || echo 1) > "$SANDBOX/rc2" &
wait
RCSUM=$(( $(cat "$SANDBOX/rc1") + $(cat "$SANDBOX/rc2") ))
if [ "$RCSUM" -eq 1 ]; then ok "併發 claim 競態：恰好一個成功"; else bad "併發 claim 競態（rc 和=${RCSUM}）"; fi

echo "== 憲法結構（ADR-16）=="
LAST_LINE=$(grep -v '^[[:space:]]*$' "$REPO_ROOT/CLAUDE.md" | tail -1)
if [ "$LAST_LINE" = "@docs/rules/PROMOTED.md" ]; then
  ok "@ref 是 CLAUDE.md 最後一行（prompt cache 前綴不被可變內容打斷）"
else
  bad "@ref 不是 CLAUDE.md 最後一行（got: ${LAST_LINE}）——可變內容必須居末"
fi

echo "== CJK 變數名回歸（pitfalls-kb: bash-multibyte-varname）=="
if perl -ne 'exit 1 if /\$[A-Za-z_][A-Za-z0-9_]*[^\x00-\x7F]/' \
     "$REPO_ROOT"/.claude/skills/*/scripts/*.sh; then
  ok "所有 script 無 \$var 緊接非 ASCII"
else
  bad "發現 \$var 緊接非 ASCII（跑 perl -pi -e 's/\\\$([A-Za-z_][A-Za-z0-9_]*)(?=[^\\x00-\\x7F])/\\\${\$1}/g' 修正）"
fi

echo
echo "結果: $PASS 通過, $FAIL 失敗"
[ "$FAIL" -eq 0 ]
