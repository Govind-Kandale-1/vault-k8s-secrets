data "aws_caller_identity" "current" {}

# ─── ROOT PASSWORD (bootstrapping only — Vault takes over after init) ─────────

resource "random_password" "db_root" {
  length           = 32
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

resource "aws_secretsmanager_secret" "db_root_password" {
  name                    = "${var.cluster_name}/rds/vault-root-password"
  description             = "Bootstrap password for Vault database engine root user"
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "db_root_password" {
  secret_id     = aws_secretsmanager_secret.db_root_password.id
  secret_string = random_password.db_root.result
}

# ─── SECURITY GROUP ───────────────────────────────────────────────────────────

resource "aws_security_group" "rds" {
  name        = "${var.cluster_name}-rds-sg"
  description = "Allow PostgreSQL from EKS nodes only"
  vpc_id      = var.vpc_id

  ingress {
    description     = "PostgreSQL from EKS nodes"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [var.eks_node_sg_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.cluster_name}-rds-sg" }
}

# ─── DB SUBNET GROUP ──────────────────────────────────────────────────────────

resource "aws_db_subnet_group" "main" {
  name       = "${var.cluster_name}-db-subnet"
  subnet_ids = var.private_subnet_ids

  tags = { Name = "${var.cluster_name}-db-subnet-group" }
}

# ─── RDS POSTGRESQL ───────────────────────────────────────────────────────────

resource "aws_db_instance" "postgres" {
  identifier        = "${var.cluster_name}-postgres"
  engine            = "postgres"
  engine_version    = "15.7"
  instance_class    = var.db_instance_class
  allocated_storage = var.db_allocated_storage
  storage_encrypted = true

  db_name  = var.db_name
  username = var.db_username
  password = random_password.db_root.result

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]

  multi_az               = false
  publicly_accessible    = false
  skip_final_snapshot    = true
  deletion_protection    = false

  # Required for Vault dynamic credentials — allows creating/dropping roles
  parameter_group_name = aws_db_parameter_group.postgres.name

  tags = { Name = "${var.cluster_name}-postgres" }
}

resource "aws_db_parameter_group" "postgres" {
  name   = "${var.cluster_name}-postgres15"
  family = "postgres15"

  parameter {
    name  = "log_connections"
    value = "1"
  }

  parameter {
    name  = "log_disconnections"
    value = "1"
  }
}
