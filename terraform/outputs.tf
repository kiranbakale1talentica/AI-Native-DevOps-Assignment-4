output "namespaces_created" {
  description = "Names of Kubernetes namespaces created by Terraform"
  value       = [for ns in kubernetes_namespace.platform : ns.metadata[0].name]
}

output "kube_context" {
  description = "Kubernetes context used"
  value       = var.kube_context
}

output "kong_proxy_nodeport" {
  description = "NodePort for Kong proxy (HTTP)"
  value       = 32080
}

output "kong_admin_service" {
  description = "Kong Admin API service (access via kubectl port-forward)"
  value       = "kong-kong-admin.kong.svc.cluster.local:8001"
}

output "user_service_endpoint" {
  description = "User service ClusterIP endpoint (internal)"
  value       = "user-service-user-service.user-service.svc.cluster.local:8080"
}

output "crowdsec_lapi_endpoint" {
  description = "CrowdSec LAPI endpoint (access via kubectl port-forward)"
  value       = "crowdsec-service.ddos-protection.svc.cluster.local:8080"
}

output "crowdsec_enroll_command" {
  description = "Run this inside the CrowdSec LAPI pod to enroll the Kong bouncer"
  value       = "kubectl exec -n ddos-protection deployment/crowdsec -- cscli bouncers add kong-bouncer"
}

output "crowdsec_decisions_command" {
  description = "Command to check active CrowdSec ban decisions"
  value       = "kubectl exec -n ddos-protection deployment/crowdsec -- cscli decisions list"
}
