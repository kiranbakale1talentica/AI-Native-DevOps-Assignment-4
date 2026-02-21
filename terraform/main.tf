# -------------------------------------------------------
# Namespaces
# -------------------------------------------------------

resource "kubernetes_namespace" "platform" {
  for_each = toset(var.namespaces)

  metadata {
    name = each.key

    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      "platform"                     = "api-gateway"
    }
  }
}

# -------------------------------------------------------
# Kong OSS — DB-less mode via Helm
# -------------------------------------------------------

resource "helm_release" "kong" {
  name       = "kong"
  repository = "https://charts.konghq.com"
  chart      = "kong"
  version    = var.kong_chart_version
  namespace  = kubernetes_namespace.platform["kong"].metadata[0].name

  values = [
    file("${path.module}/kong-values.yaml")
  ]

  # Wait until all Kong pods pass their readiness probes
  wait          = true
  wait_for_jobs = true
  timeout       = 300

  depends_on = [
    kubernetes_namespace.platform,
    kubernetes_config_map.kong_plugin_request_enricher,
    kubernetes_config_map.kong_plugin_crowdsec_bouncer,
  ]
}
