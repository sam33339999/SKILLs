# 開發知識系統（Hermes）

跨模型一致的三件套：踩坑紀錄、進度追蹤、多 agent 協調。
設計總綱：**模型填內容、腳本管結構、檔案系統當記憶階層**。

完整設計與裁定紀錄見 [docs/design/2026-07-05-knowledge-system-design.md](docs/design/2026-07-05-knowledge-system-design.md)。

## 三層記憶階層

```
~/pitfalls-kb/                跨專案長期記憶 — 環境/SDK 的坑（獨立 git repo）
docs/                         專案長期記憶 — 進 git、merge 安全
  ├── pitfalls/               一坑一檔
  └── progress/tasks/         一任務一檔，狀態走 append-only 事件日誌
.git/agent-coord/             即時工作記憶 — 跨 worktree 共享、永不進版控
```

## Skills

| Skill | 入口 | 職責 |
|---|---|---|
| `pitfall-log` | `.claude/skills/pitfall-log/` | 記坑、召回、版本生命週期、夢遊固化 |
| `progress-track` | `.claude/skills/progress-track/` | 任務追蹤、append-only 狀態日誌、ROADMAP 生成 |
| `agent-coord` | `.claude/skills/agent-coord/` | 黑板＋信箱，跨 worktree 多 agent 協調 |

## 常用命令

```bash
# 踩坑
.claude/skills/pitfall-log/scripts/pitfall.sh draft "一句話：症狀 + 解法"   # 5 秒捕捉
.claude/skills/pitfall-log/scripts/pitfall.sh search "錯誤關鍵詞"
.claude/skills/pitfall-log/scripts/pitfall.sh consolidate                  # 夢遊：產出 worklist

# 進度
.claude/skills/progress-track/scripts/track.sh add "任務標題"
.claude/skills/progress-track/scripts/track.sh update T-001 doing "開始接 OAuth"
.claude/skills/progress-track/scripts/track.sh report                     # 重生成 ROADMAP.md

# 協調（多 worktree 時）
.claude/skills/agent-coord/scripts/coord.sh status
.claude/skills/agent-coord/scripts/coord.sh claim T-001

# 測試
bash tests/run-tests.sh
```

INDEX.md / ROADMAP.md 為衍生檔案，gitignore 且**禁止手改**，跑 `reindex` / `report` 重生成。
