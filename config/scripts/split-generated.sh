#!/usr/bin/env bash
# generated.tf（terraform plan -generate-config-out の出力）を用途別のファイルに分割する。
#   generated-alerts.tf / generated-dashboards.tf / generated-synthetics.tf
# 使い方: ./scripts/split-generated.sh [入力ファイル]   (既定: generated.tf)
set -euo pipefail

IN="${1:-generated.tf}"
[ -f "$IN" ] || { echo "$IN が見つかりません" >&2; exit 1; }

: > generated-alerts.tf; : > generated-dashboards.tf; : > generated-synthetics.tf

# トップレベルの resource ブロック（行頭 "resource" ～ 行頭 "}"）をリソース種別で振り分ける。
# ブロック直前のコメント行は次のブロックと一緒に出力する。
awk '
  function target(t) {
    if (t ~ /^newrelic_(alert_policy|nrql_alert_condition|notification_destination|notification_channel|workflow)$/) return "generated-alerts.tf"
    if (t == "newrelic_one_dashboard") return "generated-dashboards.tf"
    if (t ~ /^newrelic_synthetics_/) return "generated-synthetics.tf"
    return "generated-other.tf"
  }
  /^resource "/ { split($0, a, "\""); out = target(a[2]); inblk = 1
                  if (pending != "") { printf "%s", pending >> out; pending = "" } }
  inblk { print >> out; if ($0 ~ /^}/) { inblk = 0; print "" >> out }; next }
  /^#/  { pending = pending $0 "\n"; next }
  { pending = "" }
' "$IN"

# 生成された HCL の既知の不具合を補正する（内容は scripts/fix-generated.py を参照）
python3 "$(dirname "$0")/fix-generated.py"

for f in generated-*.tf; do
  [ -s "$f" ] || rm -f "$f"
done
# 元ファイルを残すと resource が重複するため、Terraform が読み込まない名前に退避する
mv "$IN" "$IN.orig"
echo "分割しました（元ファイルは $IN.orig に退避）:" >&2
ls generated-*.tf
