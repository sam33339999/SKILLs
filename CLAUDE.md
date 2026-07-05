# 專案指引

本專案是「開發知識系統」本身——三個 skill（pitfall-log / progress-track / agent-coord）及其資料層。
設計文件：`docs/design/2026-07-05-knowledge-system-design.md`（含 16 則 ADR，改動前先讀）。

## 鐵律

- INDEX.md、ROADMAP.md 是 script 生成的衍生檔案：**永遠不要手改**，跑 `reindex` / `report` 重生成（ADR-04）。
- 任務狀態、坑的復發紀錄一律**檔尾追加**，不覆寫既有行（ADR-05）。
- 召回到的坑是**待驗證假設**，先低成本驗證再套用（ADR-12）。
- scripts 需與 bash 3.2（macOS 內建）相容：不用 associative array、mapfile、`${var,,}`。
- 改 scripts 後跑 `bash tests/run-tests.sh`。

## 常駐規則（由 pitfall 升級而來）

規則本體在下方 ref 的檔案，由 `pitfall.sh promote / demote` 管理（預算 15 條、人審後才升級 — ADR-10/16）。
**本檔正文永久凍結，任何人（含模型）不再編輯；未來新增內容一律加在此節之前。**
**下方 @ref 必須是本檔最後一行**——它是全檔唯一可變部分，放最末才不會打斷 prompt cache 的前綴命中（ADR-16）。

@docs/rules/PROMOTED.md
