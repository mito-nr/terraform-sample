#!/usr/bin/env bash
# 既存の New Relic リソースを NerdGraph で列挙し、Terraform の import ブロックを用途別に出力する。
#   imports-alerts.tf / imports-dashboards.tf / imports-synthetics.tf
#
# 対象:
#   - アラートポリシー        (newrelic_alert_policy)
#   - NRQL アラートコンディション (newrelic_nrql_alert_condition)
#   - 通知 Destination        (newrelic_notification_destination)
#   - 通知 Channel            (newrelic_notification_channel) ※ Workflow が参照するため含める
#   - Workflow                (newrelic_workflow)
#   - ダッシュボード          (newrelic_one_dashboard)
#   - Synthetics モニター各種 / プライベートロケーション
#
# 必要: curl, jq
# 使い方: NEW_RELIC_ACCOUNT_ID=123 NEW_RELIC_API_KEY=NRAK-... [NEW_RELIC_REGION=US|EU] ./scripts/generate-imports.sh
set -euo pipefail

: "${NEW_RELIC_ACCOUNT_ID:?NEW_RELIC_ACCOUNT_ID を設定してください}"
: "${NEW_RELIC_API_KEY:?NEW_RELIC_API_KEY を設定してください}"
REGION="${NEW_RELIC_REGION:-US}"
# 出力先（用途別に分割）
OUT_ALERTS="${OUT_ALERTS:-imports-alerts.tf}"
OUT_DASHBOARDS="${OUT_DASHBOARDS:-imports-dashboards.tf}"
OUT_SYNTHETICS="${OUT_SYNTHETICS:-imports-synthetics.tf}"
OUT=""   # export_type が書き込む現在の出力先

case "$REGION" in
  US) ENDPOINT="https://api.newrelic.com/graphql" ;;
  EU) ENDPOINT="https://api.eu.newrelic.com/graphql" ;;
  *)  echo "NEW_RELIC_REGION は US か EU を指定してください" >&2; exit 1 ;;
esac

command -v jq >/dev/null || { echo "jq が必要です" >&2; exit 1; }

# gql <query> <cursor>  -> レスポンス JSON
gql() {
  local payload resp
  payload=$(jq -n --arg q "$1" --arg c "${2:-}" --argjson a "$NEW_RELIC_ACCOUNT_ID" \
    '{query:$q, variables:({accountId:$a} + (if $c == "" then {} else {cursor:$c} end))}')
  resp=$(curl -sS --fail-with-body -X POST "$ENDPOINT" \
    -H "Content-Type: application/json" -H "API-Key: $NEW_RELIC_API_KEY" -d "$payload")
  if jq -e '.errors' >/dev/null <<<"$resp"; then
    jq '.errors' <<<"$resp" >&2; exit 1
  fi
  echo "$resp"
}

# fetch_all <query> <list_jq_path> <cursor_jq_path> <row_jq_expr>
# カーソルを辿って全件取得し、row_jq_expr の結果（1行1件）を出力する
fetch_all() {
  local query=$1 list=$2 next=$3 row=$4 cursor="" resp
  while :; do
    resp=$(gql "$query" "$cursor")
    jq -r "($list)[] | $row" <<<"$resp"
    cursor=$(jq -r "$next // empty" <<<"$resp")
    [ -n "$cursor" ] || break
  done
}

# リソース名に使えるよう英数字と _ 以外を _ に置換
label() { printf '%s' "$1" | tr -c 'A-Za-z0-9_' '_'; }

# export_type <表示名> <tf リソース種別> <ラベル接頭辞> <query> <list_path> <cursor_path> <import_id 用 jq 式>
# import_id 用 jq 式は各要素に対して適用され、import ID 文字列を返す。
# ラベルには要素の id を使う（名前は重複・日本語の可能性があるため）。
export_type() {
  local title=$1 type=$2 prefix=$3 query=$4 list=$5 next=$6 idexpr=$7 n=0 id rid
  while IFS=$'\t' read -r id rid; do
    [ -n "$id" ] || continue
    printf 'import {\n  to = %s.%s_%s\n  id = "%s"\n}\n\n' "$type" "$prefix" "$(label "$id")" "$rid" >>"$OUT"
    n=$((n+1))
  done < <(fetch_all "$query" "$list" "$next" "[(.id // .guid), ($idexpr)] | @tsv")
  echo "  $title: $n 件" >&2
}

: > "$OUT_ALERTS"; : > "$OUT_DASHBOARDS"; : > "$OUT_SYNTHETICS"
echo "リソースを取得中 (account=$NEW_RELIC_ACCOUNT_ID, region=$REGION)..." >&2

OUT=$OUT_ALERTS
export_type "アラートポリシー" newrelic_alert_policy policy \
  'query($accountId:Int!,$cursor:String){actor{account(id:$accountId){alerts{policiesSearch(cursor:$cursor){nextCursor policies{id name}}}}}}' \
  '.data.actor.account.alerts.policiesSearch.policies' \
  '.data.actor.account.alerts.policiesSearch.nextCursor' \
  '.id'

# NRQL コンディションの import ID は "policy_id:condition_id"
export_type "NRQL アラートコンディション" newrelic_nrql_alert_condition condition \
  'query($accountId:Int!,$cursor:String){actor{account(id:$accountId){alerts{nrqlConditionsSearch(cursor:$cursor){nextCursor nrqlConditions{id policyId name}}}}}}' \
  '.data.actor.account.alerts.nrqlConditionsSearch.nrqlConditions' \
  '.data.actor.account.alerts.nrqlConditionsSearch.nextCursor' \
  '"\(.policyId):\(.id)"'

export_type "通知 Destination" newrelic_notification_destination destination \
  'query($accountId:Int!,$cursor:String){actor{account(id:$accountId){aiNotifications{destinations(cursor:$cursor){nextCursor entities{id name}}}}}}' \
  '.data.actor.account.aiNotifications.destinations.entities' \
  '.data.actor.account.aiNotifications.destinations.nextCursor' \
  '.id'

export_type "通知 Channel" newrelic_notification_channel channel \
  'query($accountId:Int!,$cursor:String){actor{account(id:$accountId){aiNotifications{channels(cursor:$cursor){nextCursor entities{id name}}}}}}' \
  '.data.actor.account.aiNotifications.channels.entities' \
  '.data.actor.account.aiNotifications.channels.nextCursor' \
  '.id'

export_type "Workflow" newrelic_workflow workflow \
  'query($accountId:Int!,$cursor:String){actor{account(id:$accountId){aiWorkflows{workflows(cursor:$cursor){nextCursor entities{id name}}}}}}' \
  '.data.actor.account.aiWorkflows.workflows.entities' \
  '.data.actor.account.aiWorkflows.workflows.nextCursor' \
  '.id'

OUT=$OUT_DASHBOARDS
# ダッシュボードの import ID はエンティティ GUID。ラベルは GUID を使う。
export_type "ダッシュボード" newrelic_one_dashboard dashboard \
  'query($cursor:String){actor{entitySearch(query:"accountId = '"$NEW_RELIC_ACCOUNT_ID"' AND type = '"'"'DASHBOARD'"'"'"){results(cursor:$cursor){nextCursor entities{guid name}}}}}' \
  '.data.actor.entitySearch.results.entities' \
  '.data.actor.entitySearch.results.nextCursor' \
  '.guid'

OUT=$OUT_SYNTHETICS
SYNTH_Q='query($cursor:String){actor{entitySearch(query:"accountId = '"$NEW_RELIC_ACCOUNT_ID"' AND domain = '"'"'SYNTH'"'"' AND type = '"'"'MONITOR'"'"'"){results(cursor:$cursor){nextCursor entities{guid name ... on SyntheticMonitorEntityOutline{monitorType}}}}}}'
SYNTH_LIST='.data.actor.entitySearch.results.entities'
SYNTH_NEXT='.data.actor.entitySearch.results.nextCursor'
# monitorType ごとに Terraform リソース種別が異なる。import ID はいずれも GUID。
synth_monitors() { # <表示名> <tf 種別> <接頭辞> <monitorType の jq 条件>
  export_type "$1" "$2" "$3" "$SYNTH_Q" "$SYNTH_LIST | map(select($4))" "$SYNTH_NEXT" '.guid'
}
synth_monitors "Synthetics モニター (Ping/Simple Browser)" newrelic_synthetics_monitor monitor '.monitorType=="SIMPLE" or .monitorType=="BROWSER"'
synth_monitors "Synthetics スクリプトモニター (API/Scripted Browser)" newrelic_synthetics_script_monitor script_monitor '.monitorType=="SCRIPT_API" or .monitorType=="SCRIPT_BROWSER"'
synth_monitors "Synthetics ステップモニター" newrelic_synthetics_step_monitor step_monitor '.monitorType=="STEP_MONITOR"'
synth_monitors "Synthetics 証明書チェック" newrelic_synthetics_cert_check_monitor cert_check_monitor '.monitorType=="CERT_CHECK"'
synth_monitors "Synthetics リンク切れチェック" newrelic_synthetics_broken_links_monitor broken_links_monitor '.monitorType=="BROKEN_LINKS"'

export_type "Synthetics プライベートロケーション" newrelic_synthetics_private_location private_location \
  'query($cursor:String){actor{entitySearch(query:"accountId = '"$NEW_RELIC_ACCOUNT_ID"' AND domain = '"'"'SYNTH'"'"' AND type = '"'"'PRIVATE_LOCATION'"'"'"){results(cursor:$cursor){nextCursor entities{guid name}}}}}' \
  "$SYNTH_LIST" "$SYNTH_NEXT" '.guid'

echo "完了: $OUT_ALERTS $OUT_DASHBOARDS $OUT_SYNTHETICS" >&2
