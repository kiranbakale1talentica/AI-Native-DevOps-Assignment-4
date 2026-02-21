# -------------------------------------------------------
# User Service — JWT Secret + Helm Release
# -------------------------------------------------------

# JWT secret stored in Kubernetes Secret (not hardcoded in values.yaml)
resource "kubernetes_secret" "user_service_jwt" {
  metadata {
    name      = "user-service-jwt-secret"
    namespace = kubernetes_namespace.platform["user-service"].metadata[0].name
    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      "app.kubernetes.io/component"  = "user-service"
    }
  }

  data = {
    JWT_SECRET = var.jwt_secret
  }

  type = "Opaque"
}

# Deploy user-service via Helm
resource "helm_release" "user_service" {
  name      = "user-service"
  chart     = "${path.module}/../helm/user-service"
  namespace = kubernetes_namespace.platform["user-service"].metadata[0].name

  values = [
    file("${path.module}/../helm/user-service/values.yaml")
  ]

  wait          = true
  wait_for_jobs = true
  timeout       = 120

  depends_on = [
    kubernetes_namespace.platform,
    kubernetes_secret.user_service_jwt,
  ]
}
