variable "ad" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "subnet_idler" {
  type        = list(string)
  description = "PRIVATE subnet ID'leri (en az 2 AZ)"
}

variable "web_sg_id" {
  type        = string
  description = "Bağlanmasına izin verilen web güvenlik grubu"
}

variable "instance_class" {
  type    = string
  default = "db.t3.micro"
}

variable "multi_az" {
  type    = bool
  default = false
}
