# 開發知識系統（Hermes）

[English](README.md) | 繁體中文

給 AI 輔助開發用的三件套：**踩坑紀錄、進度追蹤、多 agent 協調**。
設計總綱一句話：**模型填內容、腳本管結構、檔案系統當記憶階層**——所有確定性操作（編號、索引、鎖、驗證）由腳本執行，因此在 Fable / Sonnet / Haiku 上行為完全一致。

完整設計與 16 則架構決策紀錄（ADR）：[docs/design/2026-07-05-knowledge-system-design.md](docs/design/2026-07-05-knowledge-system-design.md)

## 三層記憶階層

```
~/pitfalls-kb/                跨專案長期記憶 — 環境/SDK/工具鏈的坑（獨立 git repo，跟人走）
<project>/docs/               專案長期記憶 — 進 git、merge 安全（跟專案走）
  ├── pitfalls/               一坑一檔
  ├── progress/tasks/         一任務一檔，狀態走 append-only 事件日誌
  └── rules/PROMOTED.md       常駐規則（CLAUDE.md 末行 @ref 它）
.git/agent-coord/             即時工作記憶 — 跨 worktree 共享、永不進版控
```

INDEX.md 與 ROADMAP.md 是**衍生檔案**：列入 gitignore、禁止手改，跑 `reindex` / `report` 隨時重生成。

---

## 各 Skill 在幹嘛

### `pitfall-log` — 踩坑紀錄與召回

解決「同一個坑踩兩次」的問題。每筆坑記錄六個欄位：症狀原文（grep 入口）、環境版本、root cause、解法、**dead ends（試過但無效的方向——最有價值的部分）**、prevention 一行規則。

核心機制：

- **兩段式捕捉**：解決問題當下只花 5 秒 `draft` 一句話，欄位補全交給夢遊——記錄的摩擦成本是知識系統的第一死因
- **兩層儲存**：root cause 在專案程式碼 → `docs/pitfalls/`；在 runtime/SDK/OS → `~/pitfalls-kb/`（跨專案）
- **版本生命週期**：坑是帶有效範圍的斷言（`affects_versions` / `fixed_in`），召回時比對當前版本惰性驗證；修復只改 status **永不刪檔**
- **復發追蹤**：再踩一次 `hit` 一筆；關注度 = 次數 × 時近性衰減（只推導不儲存），INDEX 頂部 🔥 區排序
- **夢遊（consolidate）**：腳本掃描產出 worklist（draft 待升格、過期待驗證、歸檔候選、制度化候選、重複候選、capture gaps），模型逐項執行——睡眠記憶固化的工程版
- **制度化（promote/demote）**：hits ≥ 3 的坑提案升入常駐規則檔（人審、預算 15 條、來源修復後提案降級）；規則檔被 CLAUDE.md 末行 @ref，CLAUDE.md 正文永久凍結
- **secret 掃描**：validate 內建 API key / token pattern 攔截，機密不入庫

### `progress-track` — 進度追蹤

解決「換 session / 換模型 / 換 worktree 後不知道做到哪」。一任務一檔（腳本配號 T-00N），狀態只有四種（todo/doing/done/blocked）。

核心機制：

- **append-only 事件日誌**：狀態變更 = 檔尾追加一行「時間 舊→新 (worktree) — 原因」，永不覆寫。原因必填——這就是推理過程的記錄點，任何模型接手讀日誌即可還原脈絡
- **狀態純推導**：frontmatter 零覆寫，目前狀態由腳本取日誌最新一筆——多 worktree 併發時 merge 衝突面歸零
- **ROADMAP 生成**：`report` 按狀態分組重生成總覽，模型與人都不手改

### `agent-coord` — 多 agent 協調（黑板＋信箱）

解決「多個 AI agent 在不同 worktree 並行，merge 前互相看不見」。資料放在 `.git/agent-coord/`——所有 worktree 共享同一個 `.git`，天然全員可見、永不捲入 merge。

核心機制：

- **六動詞協定**：`register`（hook 自動）/ `status`（全局黑板）/ `claim`（mkdir 原子鎖認領任務）/ `post`（廣播進度＋心跳）/ `send`+`inbox`（定向信箱）/ `done`（釋放＋摘要沖回任務檔）
- **heartbeat 防死鎖**：15 分鐘無心跳標 stale，其認領可被接管——掛掉的 agent 不會永久鎖死任務
- **併發安全**：一檔一寫者、O_APPEND 單行、mkdir 原子性；已通過雙進程競態測試
- 單人單 worktree 時可完全忽略這個 skill

---

## 怎麼調用（三種方式並存）

### 1. 隱式觸發（主要路徑）——正常工作就好

SKILL.md 的觸發條件寫成可判定規則，模型在對應情境自動啟用：

| 情境 | 自動發生 |
|---|---|
| 丟 bug 給模型 | debug 前先讀 INDEX / search 坑庫召回 |
| bug 折騰超過兩輪才解 | 解完自動 draft 記一筆 |
| 「開始做 X」 | 開任務、狀態進事件日誌 |
| 「進度如何？」 | report 後讀 ROADMAP 回答 |
| 多 worktree 並行 | hook 自動登記、取任務前 claim |

### 2. 顯式調用（保證觸發）

- 關鍵詞：**「記錄這個坑」**、**「跑夢遊」/「整理坑庫」**、**「進度如何」**
- 斜線命令：`/pitfall-log`、`/progress-track`、`/agent-coord`

### 3. 直接跑 CLI（不經過模型）

```bash
# 踩坑
.claude/skills/pitfall-log/scripts/pitfall.sh draft "一句話：症狀 + 解法"   # 5 秒捕捉
.claude/skills/pitfall-log/scripts/pitfall.sh draft --global "…"          # 環境層的坑
.claude/skills/pitfall-log/scripts/pitfall.sh search "錯誤關鍵詞"          # 兩層召回
.claude/skills/pitfall-log/scripts/pitfall.sh hit <id> "又踩到的脈絡"      # 記復發
.claude/skills/pitfall-log/scripts/pitfall.sh consolidate                 # 夢遊 Phase A
.claude/skills/pitfall-log/scripts/pitfall.sh promote <id>                # 升常駐規則（人審後）
.claude/skills/pitfall-log/scripts/pitfall.sh rules                       # 規則預算現況

# 進度
.claude/skills/progress-track/scripts/track.sh add "任務標題"
.claude/skills/progress-track/scripts/track.sh update T-001 doing "開始接 OAuth"
.claude/skills/progress-track/scripts/track.sh report

# 協調
.claude/skills/agent-coord/scripts/coord.sh status
.claude/skills/agent-coord/scripts/coord.sh claim T-001

# 測試
bash tests/run-tests.sh
```

---

## 建議的日常節奏

1. 正常開發，記得兩個口頭禪：踩坑後**「記錄這個坑」**、每週一次**「跑夢遊」**
2. 夢遊 worklist 的制度化/降級提案由你批准，腳本執行
3. 自行試用（dogfood）兩週後，用真實數據校正魔術數字（hits 門檻 3、stale 15 分鐘、歸檔 180 天、規則預算 15——皆為初始預設值，見設計文件 §9）

## 想在別的專案也用？

`pitfall-log` 的一半價值在跨專案（全域坑庫）。把 skill 複製到個人層即可全專案可見：

```bash
cp -R .claude/skills/pitfall-log ~/.claude/skills/
```
