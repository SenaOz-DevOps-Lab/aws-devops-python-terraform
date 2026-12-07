# modules/ag — VPC + 2 public + 2 private subnet + IGW + route table'lar.
# Proje 13'teki network.tf'nin aynısı; tek fark: adlar ve CIDR DIŞARIDAN (variable) geliyor.
# Böylece aynı kod dev, test, prod için ayrı ağ kurar. Kopyala-yapıştır yok:
# bir hatayı burada düzeltince üç ortamda birden düzelir.

data "aws_availability_zones" "mevcut" {
  state = "available"
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  azler   = slice(data.aws_availability_zones.mevcut.names, 0, var.az_sayisi)
  az_sira = { for i, az in local.azler : az => i }
}

resource "aws_vpc" "ana" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.ad}-vpc" }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.ana.id
  tags   = { Name = "${var.ad}-igw" }
}

resource "aws_subnet" "public" {
  for_each                = local.az_sira
  vpc_id                  = aws_vpc.ana.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, each.value)
  availability_zone       = each.key
  map_public_ip_on_launch = true
  tags                    = { Name = "${var.ad}-public-${each.key}", Katman = "public" }
}

resource "aws_subnet" "private" {
  for_each          = local.az_sira
  vpc_id            = aws_vpc.ana.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, each.value + 10)
  availability_zone = each.key
  tags              = { Name = "${var.ad}-private-${each.key}", Katman = "private" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.ana.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
  tags = { Name = "${var.ad}-public-rt" }
}

resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.ana.id
  tags   = { Name = "${var.ad}-private-rt" }
}

resource "aws_route_table_association" "private" {
  for_each       = aws_subnet.private
  subnet_id      = each.value.id
  route_table_id = aws_route_table.private.id
}
