# 常駐規則（script 管理：pitfall.sh promote / demote。禁止手改）
- [R-01] 含 CJK 字串的 bash script，變數展開一律 `${var}` 形式；完稿跑 perl -ne 'exit 1 if /\$\w+[^\x00-\x7F]/' 檢查。（來源: [[2026-07-05-bash-multibyte-varname]], 2026-07-05, hits: 5）
