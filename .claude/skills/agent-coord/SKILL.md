---
name: agent-coord
description: 多 agent / 多 worktree 協調。觸發條件（可判定）：(a) 本專案存在多個 git worktree 或多個並行 session 時，取任務前必先 claim；(b) 每輪重要 reasoning 前想知道其他 agent 在做什麼 → status；(c) 改動會影響其他 agent 認領的任務 → send 通知；(d) 任務完成 → done。單人單 worktree 時本 skill 可完全不用。
---

# agent-coord

黑板＋信箱。資料在 `.git/agent-coord/`（全 worktree 共享、不進版控）。
入口：`.claude/skills/agent-coord/scripts/coord.sh`（下稱 `coord.sh`）。
登記由 SessionStart hook 自動完成，你通常不需要手動 register。

## ReAct 迴圈中的用法

1. **取任務前**：`coord.sh status` 看全局 → 挑沒人認領的 → `coord.sh claim T-xxx`。
   claim 失敗 = 別人正在做，**換任務**，不要硬做；錯誤訊息會告訴你下一步。
2. **做的過程**：每完成一個重要步驟 `coord.sh post "一句話進度"`（這同時是心跳——超過 15 分鐘沒動靜，你的認領會被別人接管）。
3. **要動別人認領範圍內的東西**（共用 schema、共用介面）：先 `coord.sh send <agent> "說明"`，並在自己這邊 post 一筆。
4. **收尾**：`coord.sh done T-xxx "摘要"`——會自動釋放認領並把摘要沖回 `docs/progress/` 的任務檔（工作記憶→長期記憶）。
5. 改做別的：`coord.sh release T-xxx`（不標完成）。

## 規則

- **絕不**直接讀寫 `.git/agent-coord/` 內的檔案，一律走 coord.sh。
- status 裡標 ⚠️stale 的 agent，其認領可以 claim 接管（腳本會自動處理）。
- 有 📬 未讀提示就先 `coord.sh inbox`——別人可能在等你的回應。
- 本層是即時工作記憶：merge 前彼此可見的唯一管道是這裡，不是 git。
