# providers.tf — "Hangi Terraform sürümü, hangi eklenti (provider), hangi AWS bölgesi?"

terraform {
  # 1.10+: S3 backend'in yerleşik kilidi (use_lockfile) bu sürümle geldi; Aşama 6'da kullanacağız.
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source = "hashicorp/aws"
      # "~> 6.0" = 6.x olsun, 7'ye kendiliğinden GEÇMESİN.
      # Sabitlemeseydik: bir gün yeni ana sürüm iner, hiçbir şey değiştirmediğin kod bozulur.
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.bolge
  # Kimlik bilgisi BURADA YOK. Terraform da boto3 gibi `aws login` oturumunu / profili kendisi bulur.

  # default_tags: bu provider'ın kurduğu HER kaynağa otomatik eklenir.
  # Neden? 1) Maliyet raporunda "bu para hangi projeye gitti" görünür.
  #        2) Temizlik taramasında "Yoneten=terraform" olanları kolayca buluruz.
  # Olmasaydı: her kaynağa tek tek tags yazardık, birini unuturduk.
  default_tags {
    tags = {
      Proje   = var.proje
      Yoneten = "terraform"
    }
  }
}
