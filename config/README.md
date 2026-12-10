# New Relic 既存設定のエクスポート (Terraform)

既存の New Relic 設定を Terraform コード (HCL) として書き出すサンプルです。
Terraform 1.5 以降の `import` ブロックと `-generate-config-out` を使います。

## 対象リソース

| 種別 | Terraform リソース | import ID |
|---|---|---|
| アラートポリシー | `newrelic_alert_policy` | ポリシー ID |
| アラートコンディション (NRQL) | `newrelic_nrql_alert_condition` | `policy_id:condition_id` |
| Destination | `newrelic_notification_destination` | Destination ID |
| Channel (Workflow が参照) | `newrelic_notification_channel` | Channel ID |
| Workflow | `newrelic_workflow` | Workflow ID |
| ダッシュボード | `newrelic_one_dashboard` | エンティティ GUID |
| Synthetics モニター (Ping / Simple Browser) | `newrelic_synthetics_monitor` | モニター GUID |
| Synthetics スクリプトモニター (API / Scripted Browser) | `newrelic_synthetics_script_monitor` | モニター GUID |
| Synthetics ステップモニター | `newrelic_synthetics_step_monitor` | モニター GUID |
| Synthetics 証明書チェック | `newrelic_synthetics_cert_check_monitor` | モニター GUID |
| Synthetics リンク切れチェック | `newrelic_synthetics_broken_links_monitor` | モニター GUID |
| Synthetics プライベートロケーション | `newrelic_synthetics_private_location` | ロケーション GUID |

## 出力ファイル

| 用途 | import ブロック | 生成された HCL |
|---|---|---|
| アラート (ポリシー / コンディション / Destination / Channel / Workflow) | `imports-alerts.tf` | `generated-alerts.tf` |
| ダッシュボード | `imports-dashboards.tf` | `generated-dashboards.tf` |
| Synthetics | `imports-synthetics.tf` | `generated-synthetics.tf` |

NRQL 以外のコンディション (APM / インフラ等の旧タイプ) は対象外です。

## 手順

```bash
cd config
cp terraform.tfvars.example terraform.tfvars   # 値を編集

# 1. 既存リソースを列挙して imports-*.tf を生成 (要 curl, jq)
export NEW_RELIC_ACCOUNT_ID=<account id>
export NEW_RELIC_API_KEY=NRAK-...
export NEW_RELIC_REGION=US   # EU の場合は EU
./scripts/generate-imports.sh

# 2. import ブロックから HCL を生成し、用途別ファイルに分割
terraform init
terraform plan -generate-config-out=generated.tf
./scripts/split-generated.sh   # generated.tf は generated.tf.orig に退避される

# 3. generated-*.tf を確認・整理し、plan が差分なしになることを確認
terraform plan
```

## 注意

- `generated-*.tf` は生成直後に不完全な場合があります。`split-generated.sh` は `scripts/fix-generated.py` を呼び、既知の不具合を自動で補正します。
  - ダッシュボード変数の `default_values = []` を削除
  - Destination の `scope` ブロックを削除 (`account_id` と競合するため)
  - `expiration_duration = 0` を削除
  - プライベートロケーションの `description = null` を `""` に変更
  - `property` を持たない Destination (`WORKFLOW_AUTOMATION` 型など、プロバイダー未対応) を除外し、対応する import ブロックも削除
  - 上記以外のエラーは手で修正してください。
- Destination の `token` / `auth_custom_header` の値は `"REPLACE_ME"` に置換されます。**実際の値に置き換えるまで `apply` しないでください** (本物のトークンが上書きされます)。
- Destination の認証情報 (トークン、パスワード) は API から返らないため、生成された HCL には含まれません。必要なら変数経由で追記してください。
- `imports-*.tf` / `generated-*.tf` は機微情報を含み得るため `.gitignore` 対象です。共有する場合は内容を確認してください。
- Synthetics のシークレット (セキュアクレデンシャル) の値は API から取得できないため、スクリプト内で参照している場合は別途 `newrelic_synthetics_secure_credential` を用意してください。
- 取り込み後は state で管理されます。以降の `apply` は実環境を変更するため、差分を確認してから実行してください。
