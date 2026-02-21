variable "kube_context" {
  description = "Kubectl context to use for provider authentication"
  type        = string
  default     = "minikube"
}

variable "namespaces" {
  description = "List of Kubernetes namespaces to create for the platform"
  type        = list(string)
  default     = ["kong", "user-service", "ddos-protection"]
}

variable "kong_chart_version" {
  description = "Kong Helm chart version"
  type        = string
  default     = "2.41.1"
}

variable "jwt_secret" {
  description = "JWT signing secret for user-service. Override via TF_VAR_jwt_secret env var."
  type        = string
  sensitive   = true
  default     = "super-secret-jwt-key-change-in-prod"
}

variable "crowdsec_chart_version" {
  description = "CrowdSec Helm chart version"
  type        = string
  default     = "0.22.0"
}

variable "crowdsec_bouncer_api_key" {
  description = "API key for the Kong bouncer to authenticate with CrowdSec LAPI. Set via TF_VAR_crowdsec_bouncer_api_key or enroll post-deploy."
  type        = string
  sensitive   = true
  default     = "VhP10AjlE0sdOma8V+z2K9D25pbH2t1akcXV/D2vnqo"
}
