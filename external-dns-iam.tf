# The ExternalDNS operator cannot use web identity (its AWS API only has static
# credentials or assumeRole on top of them), so each cluster gets its own IAM
# user, restricted to the cluster's zone. The key is published in Vault, where
# the cluster ExternalSecret reads it, and both are removed on destroy.
resource "aws_iam_user" "external_dns" {
  provider      = aws.consumer
  name          = "${local.name}-external-dns"
  force_destroy = true
}

resource "aws_iam_user_policy" "external_dns" {
  provider = aws.consumer
  name     = "${local.name}-external-dns"
  user     = aws_iam_user.external_dns.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["route53:ChangeResourceRecordSets"]
        Resource = ["arn:aws:route53:::hostedzone/${aws_route53_zone.public.zone_id}"]
      },
      {
        Effect   = "Allow"
        Action   = ["route53:ListHostedZones", "route53:ListResourceRecordSets"]
        Resource = ["*"]
      },
    ]
  })
}

resource "aws_iam_access_key" "external_dns" {
  provider = aws.consumer
  user     = aws_iam_user.external_dns.name
}

resource "vault_kv_secret_v2" "external_dns" {
  mount               = "secret"
  name                = "kubernetes/${var.environment}-${var.project}/${var.cluster}/external-dns/external-dns-iam-user"
  delete_all_versions = true
  data_json = jsonencode({
    "platform.3sca.net/managed-by" = "terraform"
    "access_key_id"                = aws_iam_access_key.external_dns.id
    "secret_access_key"            = aws_iam_access_key.external_dns.secret
    "hosted_zone_id"               = aws_route53_zone.public.zone_id
    "credentials"                  = <<-EOC
      [default]
      aws_access_key_id=${aws_iam_access_key.external_dns.id}
      aws_secret_access_key=${aws_iam_access_key.external_dns.secret}
    EOC
  })
}
