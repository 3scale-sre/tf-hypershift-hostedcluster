resource "aws_security_group" "worker" {
  provider    = aws.consumer
  name        = format("%s-worker-sg", local.name)
  description = "worker security group"
  vpc_id      = var.vpc_id

  egress {
    cidr_blocks = ["0.0.0.0/0"]
    from_port   = "0"
    protocol    = "-1"
    self        = "false"
    to_port     = "0"
  }
}

# Only the management network and the VPN client networks can reach the workers
resource "aws_security_group_rule" "admin_ingress" {
  provider          = aws.consumer
  type              = "ingress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = var.admin_cidr_blocks
  security_group_id = aws_security_group.worker.id
  description       = "3scale management ingress CIDRs"
}
