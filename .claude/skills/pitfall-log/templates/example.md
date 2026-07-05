---
schema_version: 1
description: vite dev server 在 symlink 目錄下 HMR 不觸發，vite<5.2 已知問題，改 resolve.preserveSymlinks 解
tags: runtime/vite
affects_package: vite
affects_versions: "<5.2"
status: fixed
fixed_in: 5.2.0
confidence: verified
verified_on: 2026-07-05
created: 2026-07-05
---

## Symptom
改檔後瀏覽器不更新，console 無 `[vite] hmr update` 訊息。無報錯，純靜默失效。

## Context
macOS 14 / node 20.11 / vite 5.1.4 / 專案位於 symlink 目錄（pnpm workspace 連結）

## Root cause
vite 5.2 前 file watcher 用 realpath 比對變更路徑，symlink 目錄下與模組圖中的路徑不一致，HMR 事件被丟棄。

## Solution
1. `vite.config.ts` 設 `resolve: { preserveSymlinks: true }`
2. 或升級 vite ≥ 5.2（根修）

## Dead ends
- 重啟 dev server — 無效，症狀立即復現
- 改 `server.watch.usePolling: true` — 無效且 CPU 飆高，問題不在 watch 機制而在路徑比對
- 懷疑瀏覽器快取、hard reload — 無關，WS 根本沒收到 update 事件

## Prevention
pnpm workspace / symlink 目錄下用 vite，先確認版本 ≥ 5.2 或設 preserveSymlinks。

## Hits
- 2026-07-05 hermes-tracker — 初次記錄
