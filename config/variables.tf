variable "newrelic_account_id" {
  description = "エクスポート対象の New Relic アカウント ID"
  type        = string
}

variable "newrelic_api_key" {
  description = "New Relic User API Key (NRAK-...)"
  type        = string
  sensitive   = true
}

variable "newrelic_region" {
  description = "New Relic リージョン (US or EU)"
  type        = string
  default     = "US"
}
