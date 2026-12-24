# tf-hypershift-hostedcluster

The module will create a Hypershift HostedCluster in the Hub cluster using the credentials provided in the helm provider (see example below). The module expects an already set up VPC to be provided and will only create the required IAM resources, security groups and hosted zones.
The module will also configure the following:

- Optionally, Vault as the OpenShift identity provider (an OIDC client of a shared Vault OIDC provider, `identity_provider = "vault_oidc"`)
- A Vault approle that grants the cluster access to a specific Vault path so the user can install external-secrets-operator with the provide
- A public Route53 zone dedicated to the cluster (`<environment>-<project>-<cluster>.<consumer_domain>`), delegated from the consumer zone and force-destroyed with the cluster
- IAM roles for the AWS Load Balancer Operator (web identity on the cluster OIDC provider) and a per-cluster IAM user for ExternalDNS, limited to the cluster zone, whose key is published in Vault and removed on destroy
- A ConfigMap `policies/<name>-config` on the hub with the values the ACM policies read through hub templates
- Permanent per-cluster certificates on the hub (see below)d credentials.

## Version 0.5

Breaking changes with respect to 0.4:

- The GitHub OAuth application integration is gone (`github_oauth_enabled`, `github_oauth_authorized_teams`): the GitHub provider cannot create OAuth applications. Use `identity_provider = "vault_oidc"` (needs the shared provider `vault_oidc_provider`) or leave the default `none` (kubeadmin only).
- The variables `pull_secret` and `ssh_key` are removed; the chart uses the hub Secrets `hypershift-pull-secret` and `hypershift-ssh-key`.
- The `tf-vault-secret` and `tf-aws-sg-rules` modules are no longer used: every source is https/registry based, no ssh access to GitHub is needed. The IAM policies gained `ec2:DescribeDhcpOptions` and `ec2:DescribeSubnets`.
- `endpoint_access` defaults to `Private` (PrivateLink): the hub HyperShift operator must run with `--private-platform=AWS`. `Public` publishes the control plane router internet-facing.
- The cluster has its own delegated public zone: the NS records are created in `consumer_domain`.
- The destroy-time cleanup script (needs the `aws` CLI) removes load balancers, VPC endpoints, security groups and the registry bucket the cluster left behind. Set `cleanup_assume_role_arn` when the consumer account is reached through a role.

### Permanent certificates

`terraform destroy` does **not** delete two hub Certificates and their Secrets: the dev wildcard `policies/default-ingress-certificate-<name>` (`*.apps.`, `*.`, `*.apicast-staging.`, `*.apicast-production.` of the cluster domain) and the OAuth endpoint certificate `clusters/<oauth_endpoint_certificate_secret>`. A pre-install/pre-upgrade hook creates each one only when it does not exist, so destroying and recreating a cluster of the same name does not issue new certificates (Let's Encrypt allows 5 certificates per exact set of names per week). To renew a certificate or change its names, delete the Certificate and its Secret by hand; the next apply recreates them. The private keys of destroyed clusters stay on the hub until deleted: this is a deliberate exception to "everything is wiped on destroy". The ClusterIssuer named by `certificate_issuer` must be able to solve DNS-01 for the cluster domain. The helm provider does not notice template-only changes: bump `hosted-cluster/Chart.yaml` when changing the chart.

## Example usage

In `settings.tf` configure the required providers:

```hcl
provider "aws" {
  region = "us-east-1"
}

provider "helm" {
  debug = true
  kubernetes {
    host                   = "<server>"
    cluster_ca_certificate = "<certificate-authority-data>"
    client_certificate     = "<client-certificate-data>"
    client_key             = "<client-key-data>"
  }
  experiments {
    manifest = true
  }
}

provider "vault" {
  address = "https://example.com"
}
```

Then onvoke the module in `main.tf` like this:

```hcl
module "hostedcluster" {
  source                = "git@github.com:3scale-sre/tf-hypershift-hostedcluster?ref=tags/0.1.0"
  environment           = "dev"
  project               = "example"
  cluster               = "cluster"
  namespace             = "clusters"
  vpc_id                = "vpc-xxxx"
  subnet_ids            = ["subnet-xxxx"]
  oidc_bucket_name      = "my-bucket"
  consumer_domain       = "consumer.example.com"
  provider_domain       = "provider.example.com"
  release_image         = "quay.io/openshift-release-dev/ocp-release:4.14.10-multi-x86_64"
  workers_instance_type = "t3a.2xlarge"
  workers_number        = 1
  pull_secret           = "hypershift-pull-secret"
  ssh_key               = "hypershift-ssh-key"
  managedclusterset     = "hypershift"
  managedcluster_extra_labels = [
    "environment=dev",
  ]
}
```
