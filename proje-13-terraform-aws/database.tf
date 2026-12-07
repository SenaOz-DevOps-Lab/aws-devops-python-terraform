# database.tf — AŞAMA 3: PostgreSQL veritabanı (RDS), private subnet'te
#
#  [Web SG] ──5432──► [DB SG] ──► RDS PostgreSQL   (internetten yolu YOK)
#
# Neden RDS, sunucuya kendimiz PostgreSQL kursak olmaz mı?
#   Kendin kurarsan yedek, yama, disk dolması, sunucu ölünce veri kaybı SENİN sorunun.
#   RDS bunları yönetir; sen sadece bağlanırsın.
# Ücretli: db.t3.micro ≈ 0,017 $/saat + 20 GB disk. Kurulumu 5-10 dk, silinmesi ~5 dk sürer.

# RDS hangi subnet'lere kurulabileceğini bu gruptan öğrenir. En az 2 AZ ŞART;
# tek subnet verseydik: "DBSubnetGroupDoesNotCoverEnoughAZs" hatası.
resource "aws_db_subnet_group" "db" {
  name       = "${var.proje}-db-subnets"
  subnet_ids = [for s in aws_subnet.private : s.id] # PRIVATE subnet'ler
  tags       = { Name = "${var.proje}-db-subnets" }
}

resource "aws_security_group" "db" {
  name        = "${var.proje}-db-sg"
  description = "DB: sadece web sunucularindan PostgreSQL"
  vpc_id      = aws_vpc.ana.id
  tags        = { Name = "${var.proje}-db-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "db_webden" {
  security_group_id            = aws_security_group.db.id
  description                  = "Sadece web SG uzerinden 5432"
  referenced_security_group_id = aws_security_group.web.id # IP değil, "web grubundaki sunucular"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
# Egress kuralı yok: veritabanının dışarı bağlantı başlatmasına gerek yok.

resource "aws_db_instance" "db" {
  identifier     = "${var.proje}-db"
  engine         = "postgres"
  engine_version = "17" # ana sürümü sabitle; küçük güncellemeleri (17.x) AWS yapar
  instance_class = "db.t3.micro"

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true # disk şifreli; kapalı olsaydı disk kopyası ele geçince veri okunurdu

  db_name  = "uygulama"
  username = "sena"
  # Şifreyi BİZ yazmıyoruz: AWS üretir ve Secrets Manager'da saklar.
  # .tf'ye ya da .tfvars'a yazsaydık: Git'e, state'e, ekran görüntüsüne sızma riski.
  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.db.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false # internetten ERİŞİLEMEZ
  multi_az               = false # öğrenirken tek AZ (Multi-AZ = 2 kat ücret)

  # ÖĞRENİRKEN ayarları — production'da tersi olur:
  skip_final_snapshot     = true  # destroy'da "son yedek adı ver" diye durmasın
  deletion_protection     = false # production'da true: yanlışlıkla silinemez
  backup_retention_period = 0     # otomatik yedek yok -> kurulum daha hızlı
  apply_immediately       = true  # değişiklikleri bakım penceresini beklemeden uygula

  tags = { Name = "${var.proje}-db" }
}
