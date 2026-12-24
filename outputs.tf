output "name" {
  value = local.name
}

output "cluster_domain" {
  description = "Domain of the cluster; the delegated public zone and the private zone share it"
  value       = local.cluster_domain
}

output "public_zone_id" {
  value = aws_route53_zone.public.zone_id
}

output "oidc_provider_arn" {
  value = aws_iam_openid_connect_provider.oidc.arn
}

output "worker_security_group_id" {
  value = aws_security_group.worker.id
}
