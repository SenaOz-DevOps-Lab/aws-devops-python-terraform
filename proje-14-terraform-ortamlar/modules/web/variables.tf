variable "ad" {
  type        = string
  description = "Kaynak adı öneki, ör. sena-lab-dev (ALB adı en fazla 32 karakter olabilir)"
  validation {
    condition     = length(var.ad) <= 24
    error_message = "ad en fazla 24 karakter olmalı (sonuna '-web-tg' eklenince 32'yi aşmasın)."
  }
}

variable "baslik" {
  type        = string
  description = "Web sayfasındaki başlık"
}

variable "vpc_id" {
  type = string
}

variable "subnetler" {
  type        = map(string)
  description = "AZ -> public subnet ID (ag modülünün public_subnetler çıktısı)"
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "sunucu_sayisi" {
  type    = number
  default = 1
  validation {
    condition     = var.sunucu_sayisi >= 1 && var.sunucu_sayisi <= 3
    error_message = "sunucu_sayisi 1-3 arası olmalı (her AZ'de en fazla bir sunucu)."
  }
}
