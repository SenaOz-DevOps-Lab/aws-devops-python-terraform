terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # KISMİ backend: ortak kısımlar burada, "key" (state dosyasının yolu) ortam dosyasından gelir:
  #   terraform init -reconfigure -backend-config=envs/dev.s3.tfbackend
  # Böylece dev, test, prod AYRI state dosyalarında durur; birinde yapılan hata diğerine dokunmaz.
  # (Bucket Proje 13'teki bootstrap ile kuruldu.)
  backend "s3" {
    bucket       = "sena-lab-tfstate-20261207"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.bolge
  default_tags {
    tags = {
      Proje   = var.proje
      Ortam   = var.ortam # maliyet raporunda "dev ne kadar, prod ne kadar" ayrı görünür
      Yoneten = "terraform"
    }
  }
}
