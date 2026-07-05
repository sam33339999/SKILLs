---
name: progress-track
description: 開發進度追蹤。觸發條件（可判定）：(a) 開始一個新的開發任務 → add；(b) 任務狀態改變（開工/完成/被卡住）→ update；(c) 使用者問「進度如何」「現在做到哪」→ report 後讀 ROADMAP；(d) session 接手先前的工作 → 讀對應任務檔的 Status log 與 Next steps 還原脈絡。
---

# progress-track

所有結構操作走 script：`.claude/skills/progress-track/scripts/track.sh`（下稱 `track.sh`）。
**禁止**：手改 ROADMAP.md、自創任務編號、修改 Status log 的舊行。

## 操作對照（一事一命令）

| 情境 | 命令 |
|---|---|
| 新任務 | `track.sh add "標題"`（回傳檔案路徑，去補 Goal 與 Next steps） |
| 有依賴的新任務 | `track.sh add "標題" --blocked-by T-001` |
| 狀態變更 | `track.sh update T-001 doing "開始接 OAuth callback"` |
| 查單一任務 | `track.sh status T-001` |
| 查全局 | `track.sh report` 然後讀 `docs/progress/ROADMAP.md` |

## 規則

1. **update 的原因必填且要有資訊量**——它是思考鏈的落地處，寫「為什麼轉狀態」而不是「轉了狀態」。壞例：「繼續做」。好例：「API key 還沒下來，先卡住；已完成 mock 可先測 UI」。
2. 狀態只有四種：`todo | doing | done | blocked`。blocked 時順手把等什麼寫進原因。
3. 任務做完（update done）後跑 `track.sh report` 重生成 ROADMAP。
4. 接手舊任務時：先讀任務檔的 Status log（含各 worktree 的歷史）與 Next steps，**不要**憑記憶推測進度。
5. 任務檔的 Goal / Next steps 可以隨時編輯；**Status log 只能靠 update 追加**。
6. 改完任務檔跑 `track.sh validate`。
