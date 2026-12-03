variable "aws_region" {
  description = "AWS region the MCP fleet runs in. Every MCP is deployed in this one account/region."
  type        = string
  default     = "us-west-2"
}

variable "project_tag" {
  description = <<-EOT
    Tag VALUE used to discover MCP log groups via the Resource Groups Tagging
    API. Every MCP repo tags both its Lambda log group and its API Gateway
    access log group with `Project = <this value>`. Changing this only makes
    sense if the fleet-wide tag convention changes.
  EOT
  type        = string
  default     = "mcp-server"
}

variable "dashboard_name" {
  description = "Name of the account-wide CloudWatch dashboard this project creates."
  type        = string
  default     = "mcp-fleet-usage"
}

variable "environment" {
  description = <<-EOT
    Deployment environment to scope the dashboard to. MCP log groups are named
    `/aws/lambda/<mcp>-<env>` and `/aws/apigateway/<mcp>-<env>-access`, and the
    fleet runs both staging and prod under the same `Project` tag. Discovery
    keeps only the groups whose name matches this environment.

    Set to "" to include EVERY discovered environment (staging + prod commingled).
  EOT
  type        = string
  default     = "prod"
}

# ─── Account-level API Gateway logging role (see apigw_account.tf) ──────────

variable "apigw_account_role_name" {
  description = <<-EOT
    Name of the fleet-owned IAM role that API Gateway assumes to write access
    logs to CloudWatch. This is set on the account+region-level singleton
    `aws_api_gateway_account`, so it applies to EVERY API Gateway in the region,
    not just the MCP fleet.
  EOT
  type        = string
  default     = "mcp-fleet-apigw-cloudwatch"
}

# ─── Shared fleet WAF (see shared_waf.tf) ───────────────────────────────────

variable "enable_fleet_waf" {
  description = <<-EOT
    Create the shared fleet-wide WAFv2 web ACL. This must be applied (and the
    SSM parameter populated) BEFORE any MCP repo sets `use_shared_waf = true`,
    or those repos' data lookups will fail.
  EOT
  type        = bool
  default     = true
}

variable "fleet_waf_name" {
  description = "Name of the shared fleet web ACL. Also the prefix for its CloudWatch metric names."
  type        = string
  default     = "mcp-fleet-waf"
}

variable "fleet_waf_ssm_parameter" {
  description = <<-EOT
    SSM Parameter Store path where the shared web ACL's ARN is published. Each
    MCP repo reads this path to associate its API Gateway stage. Changing it
    means changing `shared_waf_ssm_parameter` in every MCP repo too.
  EOT
  type        = string
  default     = "/mcp-fleet/waf/web_acl_arn"
}

variable "fleet_waf_default_rate_limit_per_5min" {
  description = <<-EOT
    Per-IP limit applied by the catch-all rule to requests whose Host matches no
    member — chiefly the default `execute-api` endpoints, which no MCP disables.
    Defaults to 300, the value most of the fleet already uses.
  EOT
  type        = number
  default     = 300
}

variable "fleet_waf_members" {
  description = <<-EOT
    The MCPs fronted by the shared web ACL: map of short key -> custom domain
    and per-IP 5-minute rate limit. Each entry becomes one rate-based rule
    scoped to that Host, preserving the limit that MCP's own ACL enforced.

    The key is used in rule and CloudWatch metric names, so keep it short and
    limited to [A-Za-z0-9_-]. `host` must be the custom domain the MCP actually
    serves on — a mismatch silently means that MCP is only covered by the
    catch-all rule.

    Defaults mirror each repo's prod.tfvars as of 2026-08-23. When onboarding a
    new MCP, add it here and apply BEFORE flipping the repo to the shared WAF.

    `allow_large_body = true` exempts that Host from the managed 8 KB body
    size rule (see "large-body exemption" in shared_waf.tf). Set it ONLY for
    a server that takes inline GeoJSON polygons AND sets
    `server_max_body_bytes` in its config.yaml -- with the exemption on, that
    setting is the only body size limit below API Gateway's 10 MB. (The ADU Fit
    Check survey reader takes survey images and enforces its own 1.5 MB limit.)

    `probe = false` leaves a member out of the fleet probe: for an API on the
    shared WAF that is not an MCP server, which the probe would report as failing.
  EOT
  type = map(object({
    host                = string
    rate_limit_per_5min = number
    allow_large_body    = optional(bool, false)
    probe               = optional(bool, true)
  }))
  default = {
    ebird               = { host = "ebird.codeforanchorage.org", rate_limit_per_5min = 50 }
    census              = { host = "us-census.codeforanchorage.org", rate_limit_per_5min = 2000 }
    anchorage-gis       = { host = "anchorage-gis.codeforanchorage.org", rate_limit_per_5min = 2000, allow_large_body = true } # 2026-11-17: same reason as eCode; used alongside it
    alaska-geoportal    = { host = "alaska-geoportal.codeforanchorage.org", rate_limit_per_5min = 300, allow_large_body = true }
    alaska-checkbook    = { host = "alaska-checkbook.codeforanchorage.org", rate_limit_per_5min = 2000 }  # 2026-11-29: new; mirrors its prod.tfvars, same reason as eCode
    anchorage-checkbook = { host = "checkbook.codeforanchorage.org", rate_limit_per_5min = 2000 }         # 2026-11-17: same reason as eCode
    anchorage-ecode     = { host = "anchorage-ecode.codeforanchorage.org", rate_limit_per_5min = 2000 }   # 2026-11-13: attorneys via Claude.ai share Anthropic egress IPs
    anchorage-parcels   = { host = "anchorage-parcels.codeforanchorage.org", rate_limit_per_5min = 2000 } # 2026-11-17: same reason as eCode
    audubon-iba         = { host = "audubon-iba.codeforanchorage.org", rate_limit_per_5min = 300 }
    living-atlas        = { host = "living-atlas.codeforanchorage.org", rate_limit_per_5min = 300 }
    sandiego-city       = { host = "sandiego-city-gis.codeforanchorage.org", rate_limit_per_5min = 300 }
    sandiego-regional   = { host = "sandiego-regional-gis.codeforanchorage.org", rate_limit_per_5min = 300, allow_large_body = true }
    # 2026-11-30: not an MCP. The ADU Fit Check survey reader (adu-fit-check repo), on its
    # default execute-api address. 300 per 5 minutes per IP (about 100 survey reads) is
    # generous on purpose: groups test it together from one office network. Its own
    # daily quota (400 reads) caps the spend.
    adu-survey-reader = { host = "61ifxlzls9.execute-api.us-west-2.amazonaws.com", rate_limit_per_5min = 300, allow_large_body = true, probe = false }
    worcester         = { host = "worcester-gis.codeforanchorage.org", rate_limit_per_5min = 300 }
    alaska-law        = { host = "alaska-law.codeforanchorage.org", rate_limit_per_5min = 2000 } # 2026-12-02: new; mirrors its prod.tfvars, same reason as eCode
    # 2026-12-02: new; mirrors its prod.tfvars. probe = false only until the DNS records for the
    # custom domain exist at DreamHost: remove it then.
    alaska-legislation = { host = "alaska-legislation.codeforanchorage.org", rate_limit_per_5min = 2000, probe = false }
  }

  validation {
    condition     = alltrue([for k in keys(var.fleet_waf_members) : can(regex("^[A-Za-z0-9_-]+$", k))])
    error_message = "fleet_waf_members keys must match [A-Za-z0-9_-]+ (they become WAF rule and CloudWatch metric names)."
  }
}

# ─── Fleet MCP-route 4xx alarms (see mcp_4xx_alarms.tf) ─────────────────────

variable "enable_mcp_4xx_alarms" {
  description = <<-EOT
    Create, for every discovered API Gateway access log group, a metric filter
    counting 4xx responses on `POST /mcp` plus an alarm on it. Replaces the
    per-repo `apigw-4xx-probing` alarms' signal without their edge-scanner noise.
  EOT
  type        = bool
  default     = true
}

variable "mcp_4xx_alarm_threshold" {
  description = "Alarm when the count of 4xx responses on POST /mcp in one period reaches this value."
  type        = number
  default     = 100
}

variable "mcp_4xx_alarm_period_seconds" {
  description = "Evaluation period for the MCP-route 4xx alarms, in seconds. One period is evaluated."
  type        = number
  default     = 300
}

variable "fleet_alarm_sns_topic_arn" {
  description = <<-EOT
    ARN of an existing SNS topic the fleet alarms should notify. Leave empty
    (the default) to have this project create its own `fleet_alarm_sns_topic_name`
    topic and, if `fleet_alarm_email` is set, an email subscription to it.
  EOT
  type        = string
  default     = ""
}

variable "fleet_alarm_sns_topic_name" {
  description = "Name of the SNS topic created when `fleet_alarm_sns_topic_arn` is empty."
  type        = string
  default     = "mcp-fleet-alarms"
}

variable "fleet_alarm_email" {
  description = <<-EOT
    Email address subscribed to the project-created fleet alarm topic. Ignored
    when `fleet_alarm_sns_topic_arn` is supplied. Keep the value out of git —
    put it in a `*.auto.tfvars` file, which is gitignored and auto-loaded.
  EOT
  type        = string
  default     = ""
}

variable "enable_fleet_probe" {
  description = "Run the scheduled fleet probe Lambda (probe/fleet_probe.py) and its per-MCP + heartbeat alarms (fleet_probe.tf)."
  type        = bool
  default     = true
}

variable "fleet_probe_schedule" {
  description = "EventBridge schedule for the fleet probe. Keep fleet_probe_period_seconds equal to it, or the alarms read empty periods."
  type        = string
  default     = "rate(15 minutes)"
}

variable "fleet_probe_period_seconds" {
  description = "Alarm period for the probe metrics; must match fleet_probe_schedule (900 = 15 minutes)."
  type        = number
  default     = 900
}

variable "fleet_probe_extra_targets" {
  description = "Probe targets with no fleet_waf_members entry (no custom domain). modern=false runs core checks only."
  type = map(object({
    url    = string
    modern = bool
  }))
  default = {
    boston = { url = "https://c3xrp8nzdf.execute-api.us-west-2.amazonaws.com/prod/mcp", modern = true }
  }
}

variable "fleet_probe_legacy_only" {
  description = "fleet_waf_members names that get core checks only (up + serving tools), not 2026-07-28 conformance. Remove a name once that server is dual-era."
  type        = list(string)
  default     = ["census"]
}

variable "fleet_probe_notify" {
  description = "Send fleet-probe alarm/OK notifications to the fleet SNS topic. Set false for the first apply (or maintenance) so freshly created alarms settling INSUFFICIENT_DATA -> OK, and the heartbeat's pre-first-run ALARM, don't email; flip to true once they read OK."
  type        = bool
  default     = true
}
