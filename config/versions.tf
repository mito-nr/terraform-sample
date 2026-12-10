terraform {
  # import ブロックの config 生成 (-generate-config-out) には 1.5 以上が必要
  required_version = ">= 1.5"
  required_providers {
    newrelic = {
      source  = "newrelic/newrelic"
      version = "~> 3.95"
    }
  }
}
