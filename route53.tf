resource "aws_route53_zone" "internal" {
  provider      = aws.consumer
  force_destroy = true
  name          = "${local.name}.hypershift.local"

  vpc {
    vpc_id     = var.vpc_id
    vpc_region = data.aws_region.current.name
  }
}

# Private view of the cluster domain, associated to the VPC
resource "aws_route53_zone" "private" {
  provider      = aws.consumer
  force_destroy = true
  name          = local.cluster_domain

  vpc {
    vpc_id     = var.vpc_id
    vpc_region = data.aws_region.current.name
  }
}

# Public zone dedicated to this cluster, delegated from the consumer zone. The
# ingress operator and external-dns write their records here, so destroying the
# zone (force_destroy) removes every record the cluster ever created.
resource "aws_route53_zone" "public" {
  provider      = aws.consumer
  force_destroy = true
  name          = local.cluster_domain
}

resource "aws_route53_record" "delegation" {
  provider = aws.consumer
  zone_id  = data.aws_route53_zone.consumer.zone_id
  name     = local.cluster_domain
  type     = "NS"
  ttl      = 300
  records  = aws_route53_zone.public.name_servers
}
