# Modülün GİRDİLERİ. Modül dışarıdaki hiçbir şeyi doğrudan göremez; ne lazımsa buradan gelir.

variable "ad" {
  type        = string
  description = "Kaynak adı öneki, ör. sena-lab-dev"
}

variable "vpc_cidr" {
  type        = string
  description = "VPC IP aralığı. Ortamlar ÇAKIŞMASIN diye farklı verilir (10.1/10.2/10.3)."
  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "Geçerli bir CIDR olmalı, ör. 10.1.0.0/16"
  }
}

variable "az_sayisi" {
  type    = number
  default = 2
  validation {
    condition     = var.az_sayisi >= 2 && var.az_sayisi <= 3
    error_message = "ALB ve RDS en az 2 AZ ister."
  }
}
