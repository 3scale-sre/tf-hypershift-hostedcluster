variable "project" {
  type = string
}
variable "environment" {
  type = string
}
variable "cluster" {
  type = string
}
variable "namespace" {
  type = string
}
variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}
variable "oidc_bucket_name" {
  type = string
}
variable "provider_domain" {
  type    = string
  default = ""
}

variable "consumer_domain" {
  type = string
}

variable "release_image" {
  type = string
}
variable "worker_instance_type" {
  type    = string
  default = "t3a.2xlarge"
}
variable "worker_autoscaling" {
  type = object({
    min     = number
    max     = number
    enabled = bool
  })
  default = {
    min     = 0
    max     = 0
    enabled = false
  }
}

variable "worker_replicas" {
  type    = number
  default = 1
}
variable "worker_arch" {
  type    = string
  default = "amd64"
}
variable "fips_enabled" {
  type    = bool
  default = false
}
variable "identity_provider" {
  type        = string
  default     = "none"
  description = "Identity provider of the cluster OAuth server: none (kubeadmin only) or vault_oidc"
  validation {
    condition     = contains(["none", "vault_oidc"], var.identity_provider)
    error_message = "identity_provider must be one of: none, vault_oidc."
  }
}
variable "vault_address" {
  type        = string
  default     = "https://vault.mgmt.3sca.net"
  description = "Public address of Vault; also the issuer host. Must be reachable by the hosted control plane"
}
variable "vault_oidc_provider" {
  type        = string
  default     = "hcp-dev"
  description = "Name of the shared Vault OIDC provider (declared in vault-config)"
}
variable "vault_oidc_key" {
  type    = string
  default = "hcp-dev"
}
variable "vault_oidc_groups" {
  type        = list(string)
  default     = ["3scale-sre"]
  description = "Names of the shared Vault identity groups allowed to log in"
}
variable "vault_extra_read_paths" {
  type        = list(string)
  default     = []
  description = "Extra KV v2 paths (relative to the secret mount) the cluster AppRole may read"
}
variable "admin_cidr_blocks" {
  type = list(string)
  default = [
    "10.32.0.0/16", # Management network
    "10.33.0.0/16", # UDP VPN client network
    "10.34.0.0/16", # TCP VPN client network
  ]
}
variable "certificate_issuer" {
  type        = string
  default     = "letsencrypt-production"
  description = "Hub ClusterIssuer that signs the permanent per-cluster certificates (dev wildcard and OAuth endpoint)"
}
variable "cli_image" {
  type        = string
  default     = "quay.io/openshift/origin-cli@sha256:42760bb8053b948817a539eaaf68dc3c76cf07cf11c2787361f387531ffbbdce"
  description = "Image with kubectl used by the post-install hook"
}
variable "oauth_endpoint_certificate_secret" {
  type    = string
  default = ""
}

variable "deploy_vault_app_role" {
  type    = bool
  default = false
}

variable "managedclusterset" {
  type    = string
  default = "hypershift"
}
variable "managedcluster_extra_labels" {
  type    = list(string)
  default = []
}

variable "tolerations" {
  type = list(object({
    key      = string
    operator = string
    value    = string
    effect   = string
  }))
  default = []
}
variable "node_selector" {
  type = list(object({
    key   = string
    value = string
  }))
  default = []
}
variable "cleanup_assume_role_arn" {
  type        = string
  default     = ""
  description = "Role the destroy-time cleanup script assumes in the consumer account. Empty uses the ambient credentials"
}
variable "endpoint_access" {
  type        = string
  default     = "Private"
  description = "Publishing scope of the control plane endpoints: Public, PublicAndPrivate or Private. Private needs the HyperShift operator installed with --private-platform=AWS (PrivateLink)"
  validation {
    condition     = contains(["Public", "PublicAndPrivate", "Private"], var.endpoint_access)
    error_message = "endpoint_access must be one of: Public, PublicAndPrivate, Private."
  }
}

variable "cluster_admins" {
  type        = list(string)
  default     = ["3scale-sre"]
  description = "Groups bound to cluster-admin by the rbac-cluster-admin policy (hub ConfigMap key cluster-admins)"
}

variable "cluster_editors" {
  type        = list(string)
  default     = []
  description = "Groups bound to cluster edit by the rbac-cluster-edit policy (hub ConfigMap key cluster-editors)"
}

variable "router_default_replicas" {
  type    = number
  default = 1
}
