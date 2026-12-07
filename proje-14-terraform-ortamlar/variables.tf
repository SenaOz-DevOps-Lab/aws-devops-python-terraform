# Ortama göre DEĞİŞEN her şey burada değişken; değerleri envs/<ortam>.tfvars veriyor.

variable "proje" {
  type    = string
  default = "sena-lab"
}

variable "bolge" {
  type    = string
  default = "us-east-1"
}

variable "ortam" {
  type        = string
  description = "dev, test ya da prod"
  validation {
    condition     = contains(["dev", "test", "prod"], var.ortam)
    error_message = "ortam: dev, test ya da prod olmalı."
  }
}

variable "vpc_cidr" {
  type = string
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "web_sunucu_sayisi" {
  type    = number
  default = 1
}

variable "veritabani_acik" {
  type        = bool
  description = "RDS kurulsun mu? (dev/test'te kapalı: maliyet ve 10 dk kurulum süresi)"
  default     = false
}

variable "db_instance_class" {
  type    = string
  default = "db.t3.micro"
}

variable "db_multi_az" {
  type    = bool
  default = false
}
