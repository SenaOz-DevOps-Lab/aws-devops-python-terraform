# variables.tf — Dışarıdan değiştirilebilen ayarlar (fonksiyon parametresi gibi).
# Kullanımı: var.proje, var.bolge ...
# Değer verme yolları: default, -var "proje=x", .tfvars dosyası, TF_VAR_proje ortam değişkeni.

variable "proje" {
  type        = string
  description = "Kaynak adlarının öneki (ör. sena-lab-vpc)"
  default     = "sena-lab"
}

variable "bolge" {
  type        = string
  description = "AWS bölgesi"
  default     = "us-east-1"
}

variable "vpc_cidr" {
  type        = string
  description = "VPC'nin IP aralığı"
  default     = "10.0.0.0/16"

  # validation: yanlış değeri AWS'ye gitmeden, plan aşamasında yakalar
  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr geçerli bir CIDR olmalı, ör. 10.0.0.0/16"
  }
}

variable "az_sayisi" {
  type        = number
  description = "Kaç Availability Zone kullanılsın"
  default     = 2

  validation {
    # ALB ve RDS en az 2 farklı AZ'de subnet ister; 1 verseydik Aşama 3-4'te hata alırdık.
    condition     = var.az_sayisi >= 2 && var.az_sayisi <= 3
    error_message = "az_sayisi 2 ya da 3 olmalı (ALB ve RDS en az 2 AZ ister)."
  }
}

variable "instance_type" {
  type        = string
  description = "Web sunucularının boyutu"
  default     = "t3.micro"
}
