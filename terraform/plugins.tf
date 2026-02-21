# -------------------------------------------------------
# Kong Custom Lua Plugins — Phase 12
# ConfigMaps are mounted into the Kong pod by the Helm chart
# via plugins.configMaps in kong-values.yaml.
# -------------------------------------------------------

resource "kubernetes_config_map" "kong_plugin_request_enricher" {
  metadata {
    name      = "kong-plugin-request-enricher"
    namespace = kubernetes_namespace.platform["kong"].metadata[0].name

    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      "app.kubernetes.io/component"  = "kong-plugin"
      "platform"                     = "api-gateway"
    }
  }

  data = {
    "handler.lua" = file("${path.module}/../kong-plugins/request-enricher/handler.lua")
    "schema.lua"  = file("${path.module}/../kong-plugins/request-enricher/schema.lua")
  }
}
