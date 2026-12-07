# github-oidc/main.tf — GitHub Actions'ın AWS'ye ANAHTARSIZ girmesi için kimlik altyapısı.
#
# Eski yol: AWS_ACCESS_KEY_ID + AWS_SECRET_ACCESS_KEY'i GitHub secret'ına koymak.
#   Sorun: anahtar süresiz. Log'a basılır, yanlış repoya kopyalanırsa silinene kadar geçerli.
# OIDC yolu: Her workflow çalışmasında GitHub "ben şu reponun şu işiyim" diye imzalı bir jeton üretir,
#   AWS jetonu doğrular ve ~1 saatlik geçici kimlik verir. Saklanan bir sır YOK.
#
# Bu küçük proje bir kez kurulur; state'i yerelde kalır (.gitignore'da).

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
    tags = { Proje = "sena-lab", Yoneten = "terraform", Amac = "github-oidc" }
  }
}

variable "github_repo" {
  type        = string
  description = "ORG/REPO — GitHub'daki adla BİREBİR aynı olmalı"
  default     = "SenaOz-DevOps-Lab/aws-devops-python-terraform"
}

# GitHub, jetondaki "sub" alanına org ve repo adının yanına değişmeyen sayısal ID'lerini de ekliyor:
#   repo:SenaOz-DevOps-Lab@321100255/aws-devops-python-terraform@1486736886:ref:refs/heads/main
# Ad değişse ya da silinen bir repo adı başkası tarafından alınsa bile ID'ler aynı kalmaz;
# bu sayede rol yalnızca BU repoya güvenir. (Gerçek değer CloudTrail'deki reddedilen
# AssumeRoleWithWebIdentity kaydından okundu.)
variable "github_org_id" {
  type    = string
  default = "321100255"
}

variable "github_repo_id" {
  type    = string
  default = "1486736886"
}

locals {
  org_ad  = split("/", var.github_repo)[0]
  repo_ad = split("/", var.github_repo)[1]
  sub_on_ek = [
    "repo:${local.org_ad}@${var.github_org_id}/${local.repo_ad}@${var.github_repo_id}", # yeni biçim (ID'li)
    "repo:${var.github_repo}",                                                          # eski biçim
  ]
}

variable "state_bucket" {
  type    = string
  default = "sena-lab-tfstate-20261207"
}

# AWS'ye "GitHub'ın jetonlarına güven" diyen kayıt (hesapta bir tane olur)
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_iam_role" "github_actions" {
  name        = "github-actions-terraform"
  description = "GitHub Actions: proje-14 dev ortami icin terraform plan/apply"

  # GÜVEN POLİTİKASI: Bu rolü KİM üstlenebilir?
  # En kritik kısım "sub" koşulu. Olmasaydı GitHub'daki HERHANGİ bir repo bu rolü üstlenip
  # senin AWS hesabına girebilirdi (OIDC'nin en tehlikeli ve en sık yapılan hatası).
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
        }
        StringLike = {
          # PR'daki plan, main'e push sonrası plan, onaylı apply/destroy — her iki biçim için
          "token.actions.githubusercontent.com:sub" = flatten([
            for on_ek in local.sub_on_ek : [
              "${on_ek}:pull_request",
              "${on_ek}:ref:refs/heads/main",
              "${on_ek}:environment:dev",
            ]
          ])
        }
      }
    }]
  })
}

# YETKİLER: dev ortamı sadece EC2/VPC/ALB kuruyor (veritabanı yok).
# AmazonEC2FullAccess bunların hepsini kapsar. Gerçek bir şirkette bu da daraltılır
# (sadece belirli tag'li kaynaklar); öğrenme projesi için kabul edilebilir bir denge.
resource "aws_iam_role_policy_attachment" "ec2" {
  role       = aws_iam_role.github_actions.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2FullAccess"
}

# State dosyasına sadece proje-14 klasöründe okuma/yazma (proje-13'ün state'ine dokunamaz)
resource "aws_iam_role_policy" "state" {
  name = "terraform-state-proje-14"
  role = aws_iam_role.github_actions.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Listeleme bucket geneli: terraform init, workspace'leri bulmak için "env:/" önekini de listeler.
        # Sadece dosya ADLARINI görür; içeriği okuyamaz (GetObject aşağıda sadece proje-14/*).
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = "arn:aws:s3:::${var.state_bucket}"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"] # Delete: kilit dosyası için
        Resource = "arn:aws:s3:::${var.state_bucket}/proje-14/*"
      },
    ]
  })
}

output "rol_arn" {
  description = "GitHub'da AWS_ROLE_ARN secret'ına bu değeri yaz"
  value       = aws_iam_role.github_actions.arn
}
