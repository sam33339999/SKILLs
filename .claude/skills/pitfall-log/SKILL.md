---
name: pitfall-log
description: 踩坑紀錄與召回。觸發條件（可判定）：(a) 一個 bug 花超過兩輪嘗試才解決 → 記錄；(b) 使用者說「記錄這個坑」→ 記錄；(c) 遇到不熟悉的錯誤訊息、開始 debug 前 → 先召回；(d) 使用者說「夢遊」或「整理坑庫」→ consolidate。
---

# pitfall-log

所有結構操作走 script：`.claude/skills/pitfall-log/scripts/pitfall.sh`（下稱 `pitfall.sh`）。
**禁止**手改 INDEX.md、手動編號、自創格式。內容品質看 `templates/example.md`，格式跟它走。

## A. 召回（debug 前先做，固定兩步）

1. 讀 `docs/pitfalls/INDEX.md` 與 `~/pitfalls-kb/INDEX.md`（不存在就跳過）——在樹上選 0-2 筆可能相關的展開細讀。行內已有 status 與版本範圍，明顯不符（如 fixed@ 且本專案版本更新）直接排除，不用開檔。
2. INDEX 沒中 → `pitfall.sh search "<錯誤訊息關鍵詞>"`（落空會自動記 query log，屬正常結果）。

命中後——**紀錄是待驗證假設，不是真理**：
3. 比對本專案版本與 `affects_versions`：範圍內 → 用最低成本方式驗證 root_cause 是否吻合，再套用 solution；超出範圍 → 該坑可能已修復，快速驗證，確認修復就把該檔 `status` 改 `fixed`、填 `fixed_in`。
4. 套用成功 → `pitfall.sh hit <id> "一句話脈絡"`（自動記時間戳＋更新 verified_on）。
5. `dead_ends` 列過的方向**不要再走**。

## B. 記錄（解完當下，5 秒）

1. 判斷層級：root cause 在本專案程式碼/業務邏輯 → 專案層；在 runtime/SDK/工具鏈/OS → 加 `--global`。
2. `pitfall.sh draft [--global] "一句話：症狀 + 解法"` — 到此為止，**不要當場補全六節**（那是夢遊的工作）。正在幫使用者做別的事時，記完立刻回到原任務。
3. 只有使用者明確要求完整記錄時才用 `pitfall.sh new <slug>` 並照 template 填全，填完跑 `pitfall.sh validate <slug>`，報錯就修到過，最後 `pitfall.sh reindex`。

## C. 夢遊（consolidate；使用者要求或排程觸發）

1. `pitfall.sh consolidate` → 產出 worklist 報告路徑，讀它。
2. 逐項執行：補全 drafts（照 template 六節，dead_ends 盡量回憶當時試過什麼）→ 過期項快速驗證改 status → 歸檔候選跑 `pitfall.sh archive <id>` → 重複項合併（dead_ends 取聯集、Hits 兩邊都保留）→ 制度化/降級候選**先向使用者提案**，批准後才跑 `pitfall.sh promote <id>` / `pitfall.sh demote <R-xx>`。規則住在 `docs/rules/PROMOTED.md`（CLAUDE.md 以 @ref 載入）；**CLAUDE.md 正文與 PROMOTED.md 都不手改**，一律走 promote/demote。
3. 每完成一項：`pitfall.sh validate <id>`。全部完成：`pitfall.sh reindex`。
4. capture gaps 節列出的落空搜尋：能回憶起後來怎麼解的就補記 draft，不能就留著。

## 鐵律

- Symptom 貼原文前先除機密（validate 會擋，但別依賴它）。
- 確認修復的坑改 status，**永不刪檔**——舊專案還在用舊版。
- `description` 一行 = 症狀關鍵詞 + 環境 + 一句結論（給 LLM 導航讀的，見 example.md 的寫法）。
