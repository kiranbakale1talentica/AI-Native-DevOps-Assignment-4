# -------------------------------------------------------
# Phase 13 — DDoS Protection: CrowdSec + Kong Bouncer
# -------------------------------------------------------
# Architecture:
#   1. CrowdSec LAPI:  Kubernetes Deployment, exposes REST decisions API
#   2. CrowdSec Agent: DaemonSet, reads Kong pod logs, detects threats
#   3. Kong bouncer:   Custom Lua plugin that queries CrowdSec LAPI decisions
#                      and blocks banned IPs before they reach the service
# -------------------------------------------------------

# ── CrowdSec Helm chart ──────────────────────────────────────────────────────
resource "helm_release" "crowdsec" {
  name       = "crowdsec"
  repository = "https://crowdsecurity.github.io/helm-charts"
  chart      = "crowdsec"
  version    = var.crowdsec_chart_version
  namespace  = kubernetes_namespace.platform["ddos-protection"].metadata[0].name

  values = [
    file("${path.module}/crowdsec-values.yaml")
  ]

  # LAPI must be available before agent connects
  wait          = true
  wait_for_jobs = true
  timeout       = 300

  depends_on = [
    kubernetes_namespace.platform,
  ]
}

# ── CrowdSec bouncer API key (stored as K8s Secret, read by Kong Lua plugin) ─
# The key is enrolled via an init-container / post-deploy job.
# For local dev, we use a pre-set known key managed via Terraform.
resource "kubernetes_secret" "crowdsec_bouncer_key" {
  metadata {
    name      = "crowdsec-bouncer-apikey"
    namespace = kubernetes_namespace.platform["kong"].metadata[0].name

    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      "platform"                     = "api-gateway"
      "component"                    = "ddos-protection"
    }
  }

  data = {
    # API key that the Kong Lua bouncer uses to authenticate with CrowdSec LAPI
    # Must be enrolled in CrowdSec after deployment (see outputs for command)
    CROWDSEC_BOUNCER_API_KEY = var.crowdsec_bouncer_api_key
  }

  type = "Opaque"
}

# ── ConfigMap: Kong Lua bouncer plugin files ─────────────────────────────────
resource "kubernetes_config_map" "kong_plugin_crowdsec_bouncer" {
  metadata {
    name      = "kong-plugin-crowdsec-bouncer"
    namespace = kubernetes_namespace.platform["kong"].metadata[0].name

    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      "platform"                     = "api-gateway"
      "component"                    = "ddos-bouncer"
    }
  }

  data = {
    "handler.lua" = file("${path.module}/../kong-plugins/crowdsec-bouncer/handler.lua")
    "schema.lua"  = file("${path.module}/../kong-plugins/crowdsec-bouncer/schema.lua")
  }

  depends_on = [kubernetes_namespace.platform]
}
