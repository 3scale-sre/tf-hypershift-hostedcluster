resource "random_bytes" "etcd_encryption_key" {
  length = 32
}

resource "helm_release" "hosted_cluster" {
  name      = local.name
  namespace = var.namespace
  chart     = "./${path.module}/hosted-cluster"

  values = [
    yamlencode({
      "name" : local.name
      "namespace" : var.namespace
      "providerDomain" : var.provider_domain
      "publicDomain" : var.consumer_domain
      "publicZoneID" : aws_route53_zone.public.zone_id
      "privateZoneID" : aws_route53_zone.private.id
      "oidcURL" : local.oidc_url
      "vpcID" : var.vpc_id
      "vpcCidrBlocks" : local.cidr_blocks
      "subnetID" : var.subnet_ids[0]
      "zone" : local.availability_zones[0]
      "region" : data.aws_region.current.name
      "roles" : {
        "controlPlaneOperator" : aws_iam_role.control_plane_operator.arn
        "imageRegistry" : aws_iam_role.openshift_image_registry.arn
        "ingress" : aws_iam_role.openshift_ingress.arn
        "cloudController" : aws_iam_role.cloud_controller.arn
        "network" : aws_iam_role.cloud_network_config_controller.arn
        "nodePool" : aws_iam_role.node_pool.arn
        "storage" : aws_iam_role.aws_ebs_csi_driver_controller.arn
      }
      "pullSecret" : "hypershift-pull-secret"
      "fipsEnabled" : var.fips_enabled
      "endpointAccess" : var.endpoint_access
      "oauthEndpointCertificateSecretName" : var.oauth_endpoint_certificate_secret
      "certificateIssuer" : var.certificate_issuer
      "cliImage" : var.cli_image
      "sshKey" : "hypershift-ssh-key"
      "releaseImage" : var.release_image
      "workers" : {
        "replicas" : var.worker_replicas
        "profile" : aws_iam_instance_profile.worker.name
        "instanceType" : var.worker_instance_type
        "securityGroup" : aws_security_group.worker.id
        "autoscaling" : var.worker_autoscaling
        "arch" : var.worker_arch
      }
      "managedClusterSet" : var.managedclusterset
      "managedClusterExtraLabels" : var.managedcluster_extra_labels
      "tolerations" : var.tolerations
      "nodeSelector" : var.node_selector
      "clusterConfig" : {
        "appsDomain" : local.cluster_domain
        "certManagerDomains" : [local.cluster_domain]
        "clusterAdmins" : [for g in var.cluster_admins : { apiGroup = "rbac.authorization.k8s.io", kind = "Group", name = g }]
        "clusterEditors" : [for g in var.cluster_editors : { apiGroup = "rbac.authorization.k8s.io", kind = "Group", name = g }]
        "routerDefaultReplicas" : var.router_default_replicas
        "vaultPath" : "kubernetes/${var.environment}-${var.project}/${var.cluster}"
      }
    })
  ]

  # this is to avoid the key being shown in the terraform output
  set {
    name  = "etcdEncryptionKey"
    value = random_bytes.etcd_encryption_key.base64

  }

  dynamic "set_sensitive" {
    for_each = (var.identity_provider == "vault_oidc" ? ["apply"] : [])
    content {
      name  = "oidc.clientSecret"
      value = vault_identity_oidc_client.this[0].client_secret
    }
  }

  dynamic "set" {
    for_each = (var.identity_provider == "vault_oidc" ? ["apply"] : [])
    content {
      name  = "oidc.clientID"
      value = vault_identity_oidc_client.this[0].client_id
    }
  }

  dynamic "set" {
    for_each = (var.identity_provider == "vault_oidc" ? ["apply"] : [])
    content {
      name  = "oidc.issuer"
      value = format("%s/v1/identity/oidc/provider/%s", var.vault_address, var.vault_oidc_provider)
    }
  }

  dynamic "set" {
    for_each = (var.deploy_vault_app_role ? ["apply"] : [])
    content {
      name  = "vault.roleID"
      value = vault_approle_auth_backend_role.this[0].role_id
    }
  }

  dynamic "set_sensitive" {
    for_each = (var.deploy_vault_app_role ? ["apply"] : [])
    content {
      name  = "vault.secretID"
      value = vault_approle_auth_backend_role_secret_id.this[0].secret_id
    }
  }

  timeout = 900

  depends_on = [
    aws_iam_openid_connect_provider.oidc,
    aws_iam_role.worker,
    aws_iam_role_policy.worker,
    aws_iam_instance_profile.worker,
    aws_iam_role.aws_ebs_csi_driver_controller,
    aws_iam_role_policy.aws_ebs_csi_driver_controller,
    aws_iam_role.cloud_controller,
    aws_iam_role_policy.cloud_controller,
    aws_iam_role.cloud_network_config_controller,
    aws_iam_role_policy.cloud_network_config_controller,
    aws_iam_role.control_plane_operator,
    aws_iam_role_policy.control_plane_operator,
    aws_iam_role.node_pool,
    aws_iam_role_policy.node_pool,
    aws_iam_role.openshift_image_registry,
    aws_iam_role_policy.openshift_image_registry,
    aws_iam_role.openshift_ingress,
    aws_iam_role_policy.openshift_ingress,
    aws_iam_role_policy.aws_load_balancer_operator,
    aws_iam_role_policy.aws_load_balancer_controller_cluster,
    vault_kv_secret_v2.external_dns,
    aws_route53_zone.internal,
    aws_route53_zone.private,
    aws_route53_zone.public,
    aws_route53_record.delegation,
    aws_security_group_rule.admin_ingress,
    vault_identity_oidc_client.this,
    vault_approle_auth_backend_role.this,
    aws_security_group.worker,
    random_bytes.etcd_encryption_key,
    null_resource.cleanup
  ]
}

# Destroy-time safety net: removes what the cloud controllers created in AWS
# (load balancers, security groups, registry bucket) and may leave behind when
# the guest is unreachable during deletion. Requires the aws CLI on the machine
# running terraform; it assumes cleanup_assume_role_arn when set.
resource "null_resource" "cleanup" {
  # these `triggers` act as a "cache" of these dependent values, so that at destroy-time
  # they still exist and refer to the same thing they used to refer to when those resources
  # existed
  triggers = {
    cluster_name = local.name
    role_arn     = var.cleanup_assume_role_arn
    region       = data.aws_region.current.name
  }

  provisioner "local-exec" {
    when    = destroy
    command = "${path.module}/cleanup-orphan-aws-resources.sh ${self.triggers.cluster_name}"
    environment = {
      CLEANUP_ROLE_ARN = self.triggers.role_arn
      AWS_REGION       = self.triggers.region
      AWS_PAGER        = ""
    }
  }
}
