# bootstrap/main.tf — Terraform state'ini saklayacak S3 bucket'ı.
#
# TAVUK-YUMURTA: State'i S3'te tutan bir proje, o S3 bucket'ını kendisi kuramaz
# (init sırasında bucket zaten var olmalı). Bu yüzden bucket bu AYRI, küçük projeyle kurulur.
# Bu projenin kendi state'i yerelde kalır (tek bucket, nadiren değişir) — .gitignore'da.
#
# Proje 13 VE Proje 14 bu bucket'ı farklı "key"lerle (klasör yolu) paylaşır.
# Maliyet: birkaç KB'lık dosyalar -> ayda 1 sentin altında. Kalıcı bırakıyoruz.

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = { Proje = "sena-lab", Yoneten = "terraform", Amac = "tfstate" }
  }
}

resource "aws_s3_bucket" "state" {
  bucket = "sena-lab-tfstate-20261207" # dünyada benzersiz olmalı

  # Bu bucket silinirse BÜTÜN projelerin state'i gider (Terraform kurduklarını "unutur").
  # prevent_destroy: `terraform destroy` bu kaynakta HATA verir. Kazara silmeye karşı kilit.
  lifecycle {
    prevent_destroy = true
  }
}

# Versioning: state bozulur/yanlış yazılırsa bir önceki sürüme dönülebilir.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

# Şifreleme: state'te veritabanı adresi, bazen şifreler bulunur.
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Hiçbir koşulda public olamasın (yanlış bir bucket policy bile açamaz).
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "state_bucket" {
  value = aws_s3_bucket.state.id
}
