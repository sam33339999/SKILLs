---
schema_version: 1
description: <症狀關鍵詞 + 環境 + 一句結論——寫給未來 LLM 導航用，見 example.md>
tags: <首個 tag 是 INDEX 分組依據，如 runtime/node、sdk/anthropic、ci>
affects_package: <套件名，專案內部問題可留空>
affects_versions: "<已知受影響範圍，如 <5.2；未知寫 unknown>"
status: active
fixed_in:
confidence: plausible
verified_on: {{DATE}}
created: {{DATE}}
---

## Symptom
<錯誤訊息「原文」貼這裡——這是之後 grep 召回的入口。⚠️ 先去除 token/key/內網域名>

## Context
<環境版本：os / node / 相關套件版本。坑常常是版本相依的>

## Root cause
<真正原因，不是表象。沒做最小重現驗證前，confidence 保持 plausible>

## Solution
<實際做了什麼。步驟化>

## Dead ends
<試過但無效的方向，每個一行＋為什麼無效——思考鏈中最有價值的部分，防止後人重走死路>

## Prevention
<一行規則。hits ≥ 3 時這行會成為 CLAUDE.md 常駐規則的提案>

## Hits
<!-- 由 pitfall.sh hit 追加，格式: - YYYY-MM-DD 專案名 — 脈絡。此節必須保持在檔案最末 -->
