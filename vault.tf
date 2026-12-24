# AppRole for externalsecrets within the hostedcluster
resource "vault_policy" "this" {
  count  = var.deploy_vault_app_role ? 1 : 0
  name   = "${local.name}-vault-approle"
  policy = <<EOT
path "secret/data/kubernetes/${var.environment}-${var.project}/common/*" {
  capabilities = ["read"]
}
path "secret/data/kubernetes/${var.environment}-${var.project}/${var.cluster}/*" {
  capabilities = ["read"]
}
%{for path in var.vault_extra_read_paths~}
path "secret/data/${path}" {
  capabilities = ["read"]
}
%{endfor~}
EOT
}

resource "vault_approle_auth_backend_role" "this" {
  count          = var.deploy_vault_app_role ? 1 : 0
  backend        = "approle"
  role_name      = "${local.name}-vault-approle"
  token_policies = [vault_policy.this[count.index].name]
}

resource "vault_approle_auth_backend_role_secret_id" "this" {
  count     = var.deploy_vault_app_role ? 1 : 0
  backend   = "approle"
  role_name = vault_approle_auth_backend_role.this[count.index].role_name
}

# OpenShift login through Vault as OIDC provider. The provider, key, scope and
# team groups are shared and declared in the vault-config root; only the
# per-cluster client and assignment live here, so destroying the cluster
# revokes the client.
data "vault_identity_group" "login" {
  for_each   = var.identity_provider == "vault_oidc" ? toset(var.vault_oidc_groups) : toset([])
  group_name = each.value
}

resource "vault_identity_oidc_assignment" "this" {
  count     = var.identity_provider == "vault_oidc" ? 1 : 0
  name      = local.name
  group_ids = [for g in data.vault_identity_group.login : g.group_id]
}

resource "vault_identity_oidc_client" "this" {
  count            = var.identity_provider == "vault_oidc" ? 1 : 0
  name             = local.name
  key              = var.vault_oidc_key
  client_type      = "confidential"
  redirect_uris    = [format("https://oauth-%s.%s/oauth2callback/vault", local.name, var.provider_domain)]
  assignments      = [vault_identity_oidc_assignment.this[0].name]
  id_token_ttl     = 3600
  access_token_ttl = 3600
}
