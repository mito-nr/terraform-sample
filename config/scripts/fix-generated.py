#!/usr/bin/env python3
"""terraform plan -generate-config-out が出力する HCL の既知の不具合を補正する。

対象ファイル: generated-alerts.tf / generated-dashboards.tf / generated-synthetics.tf
(分割後のファイルに対して実行する。何度実行しても結果は同じ)
"""
import re
import sys
from pathlib import Path

BLOCK = re.compile(r'(?:^#[^\n]*\n)*^resource "([^"]+)" "([^"]+)" \{\n.*?^\}\n\n?', re.S | re.M)


def fix_block(rtype, body):
    # 1. ダッシュボード変数: default_values = [] は最低 1 要素の検証に通らない。属性は省略可能なので削除
    if rtype == "newrelic_one_dashboard":
        body = re.sub(r'^[ \t]*default_values[ \t]*=[ \t]*\[\][ \t]*\n', '', body, flags=re.M)

    # 2. Destination: scope と account_id は競合する。scope ブロックを削除
    if rtype == "newrelic_notification_destination":
        body = re.sub(r'^  scope \{\n.*?^  \}\n', '', body, flags=re.S | re.M)

    # 3. NRQL コンディション: expiration_duration は 30〜172800。0 (=未設定) の行は削除
    if rtype == "newrelic_nrql_alert_condition":
        body = re.sub(r'^[ \t]*expiration_duration[ \t]*=[ \t]*0[ \t]*\n', '', body, flags=re.M)

    # 4. 秘密情報は API から返らず null になる。必須属性のためプレースホルダーに置換
    body = re.sub(r'= null # sensitive',
                  '= "REPLACE_ME" # sensitive: 実際の値に置き換えること（このままでは apply しない）', body)

    # 5. プライベートロケーション: description は必須
    if rtype == "newrelic_synthetics_private_location":
        body = re.sub(r'^(\s*description\s*=\s*)null', r'\1""', body, flags=re.M)
    return body


def main():
    skipped = []  # (type, name)
    files = [Path(f) for f in ("generated-alerts.tf", "generated-dashboards.tf", "generated-synthetics.tf") if Path(f).exists()]
    for f in files:
        text = f.read_text()

        def repl(m):
            rtype, name = m.group(1), m.group(2)
            block = m.group(0)
            # property ブロックを持たない Destination (WORKFLOW_AUTOMATION 等) はプロバイダー未対応のため除外
            if rtype == "newrelic_notification_destination" and not re.search(r'^  property \{', block, re.M):
                skipped.append((rtype, name))
                return ""
            return fix_block(rtype, block)

        f.write_text(BLOCK.sub(repl, text))

    # 除外したリソースの import ブロックも削除（対象の設定が無いとエラーになるため）
    for rtype, name in skipped:
        for f in Path(".").glob("imports-*.tf"):
            t = f.read_text()
            t2 = re.sub(r'import \{\n  to = %s\.%s\n  id = "[^"]*"\n\}\n\n?' % (re.escape(rtype), re.escape(name)), '', t)
            if t2 != t:
                f.write_text(t2)
        print(f"除外: {rtype}.{name} (property が無く Terraform プロバイダーで管理できない型)", file=sys.stderr)


if __name__ == "__main__":
    main()
