# 開發知識系統規劃書

**日期**：2026-07-05
**狀態**：已收斂，待實作
**範圍**：三個 Claude Code skill（`pitfall-log`、`progress-track`、`agent-coord`）及其資料層

---

## 1. 問題陳述

AI 輔助開發下有四個長期痛點，現有工具（純 docs、純記憶）都解不乾淨：

1. **跨模型歧異**：同一個 skill 在 Fable / Sonnet / Haiku 上執行，自由發揮的部分會產出不一致的結果，紀錄格式與流程逐漸發散。
2. **知識的血統與壽命**：踩坑經驗分兩種——專案自身的、與環境/SDK 版本相依的。後者跨專案復發，但也可能在新版本被修復；沒有機制知道一筆舊紀錄「還算不算數」。
3. **多 agent 併發**：多個 AI agent 在不同 git worktree 同時開發時，共享的 docs 會產生 merge 衝突，且 agent 之間在 merge 前互相不可見，無法協調。
4. **知識系統的死亡模式**：記錄摩擦太高沒人寫、錯誤紀錄誤導後人、常駐規則只進不出膨脹、該記而沒記的洞看不見。

## 2. 設計總綱

一句話：**模型填內容、腳本管結構、檔案系統當記憶階層。**

活下來的知識系統是生態不是機器——要有低摩擦的進食（兩段式捕捉）、代謝（熱升冷降）、免疫（懷疑紀錄）、排毒（secret 掃描），並從單一細胞（`pitfall-log`）開始生長。

### 2.1 三層記憶階層

```
~/pitfalls-kb/                跨專案長期記憶 — 環境/SDK 的坑（獨立 git repo，跟人走）
<project>/docs/               專案長期記憶 — 進 git、merge 安全（跟專案走）
  ├── pitfalls/               一坑一檔
  └── progress/tasks/         一任務一檔，狀態走 append-only 事件日誌
.git/agent-coord/             即時工作記憶 — 跨 worktree 共享、永不進版控
```

工作記憶 → 長期記憶的轉寫點是 `coord done`（任務摘要沖回任務檔）；
長期記憶 → 常駐規則（CLAUDE.md）的轉寫點是復發升級（見 §5.1）。

### 2.2 跨模型一致性四支柱

1. **確定性操作全部交給 script**——排版、編號、索引、鎖、驗證由 script 執行，Haiku 與 Fable 跑出 bit-identical 的結果。
2. **PageIndex 式層級 INDEX**——召回是「讀樹 → 做選擇題」而非開放式判斷，弱模型可勝任。
3. **範例驅動的 template**——弱模型跟隨 few-shot 範例的能力遠勝抽象規則；每個 template 附完整填好的範例。
4. **回饋迴路兜底**——`validate` 報錯讓模型自我修正、`claim` 失敗的錯誤訊息直接提示下一步；不依賴模型自覺記得規則。

輔助措施：SKILL.md 保持一頁內、步驟編號、命令式語句；觸發條件寫成可判定條件（「bug 花超過兩輪嘗試才解決」）而非模糊描述（「適時記錄」）。

## 3. Skill 規格

### 3.1 `pitfall-log`（踩坑紀錄）

```
.claude/skills/pitfall-log/
├── SKILL.md
├── scripts/pitfall.sh    # draft / add / hit / search / validate / reindex / consolidate
└── templates/pitfall.md
```

**資料 schema**（frontmatter）：

| 欄位 | 說明 |
|---|---|
| `schema_version` | 固定 `1`，為未來遷移預留 |
| `description` | 樹節點摘要，公式：症狀關鍵詞＋環境＋一句結論（寫給 LLM 導航用） |
| `tags` | 分類（層級樹的分支依據，如 `runtime/node`、`sdk/anthropic`） |
| `affects_package` / `affects_versions` | 已知受影響的套件與版本範圍（攤平為兩個 key，使 bash 解析零歧義） |
| `verified_on` | 最後一次確認仍踩得到的日期 |
| `status` | `draft \| active \| fixed \| stale`；`fixed` 時填 `fixed_in` |
| `confidence` | `verified \| plausible`——有最小重現驗證過的才標 verified |

**body 固定六節**：`symptom`（錯誤訊息原文，grep 入口）、`context`（環境版本）、`root_cause`、`solution`、`dead_ends`（試過但無效的方向）、`prevention`（一行規則，升級候選）。另有 append-only 的 `## Hits` 節記錄每次復發（時間戳＋專案＋一行脈絡）。

**兩段式捕捉**：解題當下只跑 `pitfall.sh draft "一句話症狀+解法"`（五秒），標 `status: draft`；欄位補全由夢遊機制的 worklist 排程處理。寫入求快，品質靠事後固化。

**兩層儲存判定**（寫成可判定規則）：root cause 在專案程式碼/業務邏輯 → `docs/pitfalls/`；root cause 在 runtime/SDK/工具鏈/OS → `~/pitfalls-kb/`。兩層 schema 與 script 完全相同。

**召回流程**（兩段式、確定性）：
1. 讀 INDEX 層級樹（一檔，含 status 與版本範圍，常可不開檔即排除）→ 推理選 1-2 筆展開
2. 未命中 → grep 全文 `symptom` 欄位（錯誤訊息原文匹配）
3. 命中後比對當前版本與 `affects`：範圍內 → 以「待驗證假設」姿態低成本驗證後套用，更新 `verified_on`、追加 `## Hits`；超出範圍 → 標「可能已修復」，驗證後填 `fixed_in`（**不刪除**，舊專案仍在用舊版）
4. 落空 → script 留一行 query log（供 capture-gap 分析）

### 3.2 `progress-track`（進度追蹤）

```
.claude/skills/progress-track/
├── SKILL.md
├── scripts/track.sh      # add / update / validate / report
└── templates/task.md
```

任務檔 frontmatter 只放**不變的欄位**：`schema_version / id / title / created / blocked_by`。狀態（todo|doing|done|blocked）與最後更新時間**不存欄位、由 script 從 Status log 最新一筆推導**——frontmatter 零覆寫，merge 衝突面徹底歸零（ADR-05 的貫徹）。
body 兩節：**Status log**（append-only 事件日誌，每行 = 時間戳＋狀態轉移＋worktree＋reason——思考鏈落地處）與 **Next steps**。可用 `[[wikilink]]` 連結相關 pitfall。

`ROADMAP.md` 由 `track.sh report` 生成、gitignore、模型禁止手改。目前狀態由 script 取 Status log 時間戳最新一筆推導，不存欄位。

### 3.3 `agent-coord`（多 agent 協作，黑板＋信箱模式）

```
.git/agent-coord/
├── agents/<agent-id>.json     # 名片：worktree、branch、目前任務、heartbeat
├── board/T-003.lock/          # mkdir 原子鎖 = 任務認領
│   └── claim.json
├── events.jsonl               # 全局 append-only 事件流
└── inbox/<agent-id>/*.json    # maildir 風格，一訊息一檔
```

**六動詞協定**（併發安全全部藏在 `coord.sh`）：

| 動詞 | 作用 | ReAct 中的時機 |
|---|---|---|
| `register` | 登記名片、起始 heartbeat | session 開始（由 SessionStart hook 自動執行） |
| `status` | 列出活躍 agent＋認領任務＋近期事件；標記 stale | 每輪 reasoning 前 |
| `claim T-xxx` | 原子認領；已被認領則失敗並提示先跑 status | 取任務前 |
| `post "msg"` | 追加進度事件，順帶更新 heartbeat | 每個重要步驟後 |
| `send <agent> "msg"` | 定向投遞 | 跨 agent 依賴通知 |
| `done T-xxx` | 釋放認領＋摘要沖回 git 任務檔 | 收尾 |

**工程要點**：認領用 `mkdir` 的 POSIX 原子性；heartbeat 超過 N 分鐘標 stale、claim 可搶（防崩潰 agent 永久鎖死任務）；一檔一寫者（agent 只寫自己名片與他人 inbox）；`events.jsonl` 以 O_APPEND 寫單行；全部 JSON/JSONL 明文，script 壞了人與模型皆可 `cat` 降級直讀。

**誠實邊界**：本層提供即時可見性與互斥，不提供事務性任務佇列。若未來需要更強保證，升級路徑是 worktree 外的共享資料庫，架構上已預留（協調層本就在 git 之外）。

## 4. 檢索設計（vectorless）

不用 embedding。兩個理由：個人/團隊坑庫的規模用不到向量檢索的優勢；且踩坑召回的典型情境（搜錯誤訊息、找版本說明）是「用詞完全不同但推理可達」——這正是推理式導航（PageIndex 路線）強、相似度檢索弱的場景。層級 INDEX 樹 + grep 全部確定性、零基礎設施、可調試。坑庫累積後天然是一個合格的 LLM wiki，可直接餵給知識圖譜工具視覺化，無需額外投資。

## 5. 代謝機制

### 5.1 復發追蹤（升溫）

- 每次召回命中並套用，script 自動 `hit`：`## Hits` 追加時間戳＋專案＋脈絡。
- **關注度分數只推導不儲存**：script 以「次數 × 時近性衰減」現算——近期踩的權重高，久未踩的自然降溫，永無「分數過期」的維護問題。
- 出口一：INDEX 樹頂部 `## 🔥 高復發` 區，召回時第一眼可見。
- 出口二：hits ≥ 3 → 產出「制度化提案」——將 `prevention` 升入 CLAUDE.md 常駐規則，從事後查變事前擋。**復發是知識放錯層的訊號。**

**修憲三約束**（CLAUDE.md 為「憲法」，改動即影響所有後續 session）：
1. 升級只出提案，**人批准才寫入**；
2. 規則預算上限（建議 15 條），滿了要進就得先淘汰；
3. 夢遊對已升級規則做**降級檢查**——對應坑已 fixed 或規則一年未攔到事，提案降回坑庫。熱升冷降必須對稱。

### 5.2 夢遊機制（consolidation，降溫與整理）

`pitfall.sh consolidate`，嚴格兩段：

**Phase A — script 掃描**（確定性，任何模型跑結果相同），產出 worklist 報告：
- draft 待升格清單（兩段式捕捉的補全排程）
- 過期偵測：`verified_on` 過久且生態版本已前進 → 待驗證
- 重複偵測：同 package＋symptom 關鍵詞重疊 → 候選合併對
- 歸檔候選：`fixed` 且 N 個月零 hits → 建議移入 `archive/`（INDEX 不列、grep 仍可達——歸檔不是刪除）
- 升級候選（hits ≥ 3）與已升級規則的降級候選
- capture-gap 清單：query log 中落空且其後無新增紀錄的搜尋
- 重算 salience、重生成 INDEX 樹

**Phase B — 模型逐項執行 worklist**（需判斷的部分）：合併重複（`dead_ends` 取聯集）、補全 draft、改寫不合公式的 description、產出修憲提案；每項完成跑 `validate`，全部完成跑 `reindex`。

觸發：手動隨時可跑＋建議 weekly 排程。只作用於兩個長期記憶層，永不碰 coord 即時層。所有移動走 `git mv`、先出報告再動手，可 revert。

### 5.3 完整生命週期

```
draft（5秒捕捉）→ 夢遊補全 → active
active → 召回命中(hit+1) → 升溫 → 制度化提案 → 人審 → CLAUDE.md（不再依賴召回）
       ↘ 降溫（fixed＋長期零 hits）→ 夢遊歸檔（INDEX 瘦身）
CLAUDE.md 規則 → 降級檢查 → 退回坑庫
召回落空 → query log → capture-gap 報告 →（人工決定補記）
```

## 6. 安全與品質

- **secret 掃描**：`validate` 內建 pattern 檢查（API key 格式、bearer token、內網域名），寫入全域層時強制——A 專案機密不得經召回流入 B 專案 context，或隨坑庫分享外洩。
- **紀錄即假設**：召回措辭固定為「待驗證假設，先低成本驗證再套用」；`confidence` 欄位區分 verified/plausible。錯誤紀錄比沒有紀錄更毒。
- **基礎設施自身要測試**：scripts（尤其 `coord.sh` 的併發路徑——雙進程同時 claim 的競態、heartbeat 過期回收）附自動化測試。
- **schema_version 從第一天存在**：現在是一行，幾百筆紀錄後才想遷移是一個下午。

## 7. 交付順序

| 階段 | 內容 | 出場條件 |
|---|---|---|
| 1 | `pitfall-log`（含 draft 流、validate、reindex、consolidate）＋ `~/pitfalls-kb` init ＋ `docs/pitfalls/` | dogfood 兩週，用真實使用校正 template 與摩擦點 |
| 2 | `progress-track` ＋ `docs/progress/` | 事件日誌與 report 流程驗證 |
| 3 | `agent-coord` ＋ SessionStart hook ＋ 併發測試 | 真的跑起多 worktree 多 agent 工作流時 |

理由：一次全建是架構師陷阱——零真實回饋下決定所有細節。`pitfall-log` 價值最直接、依賴最少；`agent-coord` 最投機，其協定細節在真實多 agent 工作流出現前都是猜測。

---

## 8. 裁定紀錄（ADR）

每則格式：**裁定** → 理由 → 捨棄的替代方案。

### ADR-01 模型填內容、腳本管結構
**裁定**：所有確定性操作（索引生成、編號、鎖、格式驗證）由 script 執行，模型只提供語意內容。
理由：跨模型歧異的最大來源是自由格式輸出；script 使 Haiku 與 Fable 的結構性輸出完全一致，並以 `validate` 報錯構成弱模型的自我修正迴路。
捨棄：純 prompt 約束（「請保持格式一致」）——在弱模型上遵循度不可靠，且無法自我修正。

### ADR-02 坑庫兩層儲存，以 root cause 位置判定
**裁定**：root cause 在專案內 → `docs/pitfalls/`；在環境/SDK/工具鏈 → `~/pitfalls-kb/`（獨立 git repo）。
理由：兩種坑的生命週期綁定對象不同（專案 vs 人）；判定規則可寫成二元條件，弱模型可執行。獨立 repo 可跨機器同步、可日後分享團隊。
捨棄：單一全域庫（專案脈絡流失、機密風險放大）；單一專案庫（換專案即重新踩坑，正是本設計要解的痛點）。

### ADR-03 版本生命週期＋惰性驗證
**裁定**：坑是帶有效範圍的斷言（`affects`/`verified_on`/`fixed_in`），正確性只在召回時刻惰性驗證；確認修復改 status 不刪檔。
理由：主動維護知識庫新鮮度在實務上不會發生（「無從下手」的根源）；惰性驗證把維護成本攤平到每次使用，且使用當下正好有驗證所需的環境。不刪檔因舊專案仍依賴舊版本知識。
捨棄：定期人工盤點（不會發生）；到期自動刪除（毀滅仍有效的舊版本知識）。

### ADR-04 衍生檔案不進 git
**裁定**：INDEX.md / ROADMAP.md 一律 gitignore，由 script 隨時重生成；模型禁止手改。
理由：生成檔是 90% merge 衝突的來源，本質是 build 產物；commit 它們等於 commit 編譯輸出。
捨棄：commit 並在 merge hook 重生成（多一套機制、仍有衝突視窗）。

### ADR-05 狀態用 append-only 事件日誌
**裁定**：任務狀態與坑的復發紀錄皆為檔尾追加，目前狀態由 script 取最新事件推導。
理由：欄位覆寫在多 worktree 下必然衝突；「兩邊各追加一行」git 幾乎總能自動合併。事件行天然攜帶 reason——思考鏈以最低成本落地，任何模型接手讀日誌即可還原脈絡，不依賴各模型不同且不留存的內部推理。
捨棄：frontmatter status 欄位覆寫（衝突熱點＋脈絡丟失）。

### ADR-06 協調層放 `.git/agent-coord/`，黑板＋信箱模式
**裁定**：即時協調資料放 git 共用目錄（所有 worktree 經 `git rev-parse --git-common-dir` 可達），採共享看板＋每 agent 信箱。
理由：需要即時共享的東西不該走 merge——放 `.git` 內天然全 worktree 可見、永不進版控。黑板滿足「召回所有 agent 進度」（ReAct 每輪讀 status），信箱滿足定向通知。mkdir 原子鎖與一檔一寫者使純檔案系統即可併發安全，零外部依賴。
捨棄：外部任務資料庫/服務（引入依賴與運維，現階段過度設計，但作為升級路徑保留）；純 docs 共享（merge 前互不可見，正是要解的問題）。

### ADR-07 hook 自動 register，不靠模型自覺
**裁定**：`coord register` 掛 SessionStart hook 自動執行。
理由：跨模型最脆弱的環節是「模型記得做某事」；Haiku 高機率遺漏。由 harness 保證的事就不留給模型。同理，`claim` 失敗訊息內嵌下一步提示——用工具回饋兜住弱模型。
捨棄：SKILL.md 指示模型自行 register（弱模型不可靠）。

### ADR-08 檢索走層級樹＋grep，不用 embedding
**裁定**：召回 = 讀 PageIndex 式 INDEX 樹做選擇 → 未中再 grep symptom 原文。
理由：個人/團隊坑庫規模下向量檢索無優勢、有基礎設施與調試成本；踩坑召回是推理式導航的優勢場景（症狀與解法用詞不同）。兩段流程確定性、對弱模型是選擇題。
捨棄：embedding RAG（殺雞用牛刀、犧牲可調試性、引入運維）。

### ADR-09 salience 只推導不儲存
**裁定**：關注度 = script 以次數 × 時近性衰減現算，不落任何分數欄位。
理由：儲存的分數必然過期，衍生資料落地就是維護債（與 ADR-04 同一原則）；時近性衰減使冷卻自動發生。
捨棄：儲存 score 欄位並定期重算（多一個會腐敗的狀態）。

### ADR-10 CLAUDE.md 升級：人審＋預算＋可降級
**裁定**：hits ≥ 3 只產生提案；人批准才寫入；規則有上限額度；夢遊做降級檢查。
理由：常駐規則影響所有後續 session，寫壞一條是系統性 bug——修憲須人審。只進不出的規則庫必然膨脹成 context 稅；代謝要雙向。
捨棄：自動寫入（弱模型寫憲法風險不可接受）；無預算無降級（重蹈「垃圾抽屜」死亡模式）。

### ADR-11 兩段式捕捉（draft → 夢遊補全）
**裁定**：解題當下僅一句話 draft，完整六欄位由 consolidation 補全。
理由：記錄摩擦是知識系統的第一死因；解題當下是最不適合填表的時刻。捕捉求快、品質靠事後固化，兩者分離各自最優。
捨棄：當下強制完整填寫（三次嫌煩後系統名存實亡）。

### ADR-12 紀錄即假設（confidence＋驗證措辭）
**裁定**：召回套用前必經低成本驗證；`confidence` 區分 verified/plausible。
理由：剛解完 bug 寫的 root_cause 常是恰好相關的表象，AI 事後合理化傾向更強；錯誤紀錄披著經驗權威外衣錨定後人，比沒有紀錄更毒。
捨棄：召回即套用（毒性紀錄無免疫機制）。

### ADR-13 secret 掃描內建於 validate
**裁定**：寫入（尤其全域層）強制掃 API key/token/內網域名 pattern。
理由：symptom 鼓勵貼錯誤原文，必然夾帶機密；全域庫跨專案且可能分享，洩漏事後補救成本極高，必須第一天就在。
捨棄：事後清理（等於不會發生）。

### ADR-14 分階段交付，pitfall-log 先行
**裁定**：pitfall-log → dogfood 兩週 → progress-track → agent-coord。
理由：一次全建是零回饋下決定所有細節的架構師陷阱；pitfall-log 價值最直接、依賴最少；agent-coord 最投機，協定細節在真實多 agent 工作流前皆為猜測。
捨棄：三 skill 一次交付。

### ADR-15 schema_version 自第一筆紀錄起存在
**裁定**：所有紀錄 frontmatter 含 `schema_version: 1`。
理由：現在是一行成本；資料累積後補加需要全量遷移。schema 演進是確定會發生的事。
捨棄：需要時再加（屆時成本已放大兩個數量級）。

### ADR-16 常駐規則住在被 @ref 的附件，憲法正文凍結，ref 必居檔案最末
**裁定**：CLAUDE.md 只放一行永久不動的 `@docs/rules/PROMOTED.md`，且該行**必須是檔案最後一行**；規則本體在該附件，僅由 `pitfall.sh promote / demote` 讀寫（預算、編號、格式全 script 管）；CLAUDE.md 正文從此凍結，未來新增內容一律加在 ref 之前。
理由：（a）把「修憲」降維成「改附件」——憲法文本零編輯風險，升降級成為可測試的確定性操作，與 ADR-01 同構。（b）**prompt cache 是前綴匹配**：規則檔是 CLAUDE.md 展開後唯一會變的部分，放最末則 promote/demote 只讓快取失效到尾端；放前面會把後方所有凍結內容一起打掉。此約束由測試看守（run-tests.sh 檢查 @ref 為最後一行），不靠人記得。注意 @ref **不改變爆炸半徑**（附件照樣載入所有 session），故 ADR-10 的人審門檻與預算/降級機制原封保留；promote 命令的使用前提就是使用者已批准。
捨棄：直接編輯 CLAUDE.md 正文（每次升級都是對憲法全文的一次手術，弱模型執行有誤傷風險，且無法以 script 保證格式與預算）；@ref 放正文中段（每次規則變動打斷其後全部快取前綴）。

---

## 9. 開放問題（留待 dogfood 期回答）

- draft 捕捉是否要進一步 hook 化（如偵測到長時間 debug 後自動提示）？
- 夢遊排程頻率（weekly 是初始猜測）與 worklist 的合理批量？
- 規則預算 15 條、hits 門檻 3、stale heartbeat N 分鐘、歸檔閾值 N 個月——所有數字皆為初始猜測，以真實使用校正。
- agent-coord 是否需要 PreCompact/SessionEnd hook 做優雅下線（release claim）？
