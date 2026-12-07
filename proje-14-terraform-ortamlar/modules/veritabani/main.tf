# modules/veritabani — RDS PostgreSQL (Proje 13 database.tf).
# Kökte "count = var.veritabani_acik ? 1 : 0" ile çağrılır: dev/test'te YOK (maliyet + 10 dk kurulum),
# prod'da VAR ve Multi-AZ. Aynı modül, ortama göre açılıp kapanıyor.

resource "aws_db_subnet_group" "db" {
  name       = "${var.ad}-db-subnets"
  subnet_ids = var.subnet_idler
  tags       = { Name = "${var.ad}-db-subnets" }
}

resource "aws_security_group" "db" {
  name        = "${var.ad}-db-sg"
  description = "DB: sadece web sunucularindan PostgreSQL"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.ad}-db-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "db_webden" {
  security_group_id            = aws_security_group.db.id
  referenced_security_group_id = var.web_sg_id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_db_instance" "db" {
  identifier     = "${var.ad}-db"
  engine         = "postgres"
  engine_version = "17"
  instance_class = var.instance_class

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name                     = "uygulama"
  username                    = "sena"
  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.db.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false
  multi_az               = var.multi_az # prod: true -> başka AZ'de canlı yedek, arıza olursa otomatik geçiş

  skip_final_snapshot     = true
  deletion_protection     = false
  backup_retention_period = var.multi_az ? 7 : 0 # prod'da 7 gün otomatik yedek
  apply_immediately       = true

  tags = { Name = "${var.ad}-db" }
}
