# network.tf — AŞAMA 1: Ağ (VPC, subnet'ler, internet kapısı, yönlendirme tabloları)
#
#   İnternet
#      │
#   [IGW] ── public route table (0.0.0.0/0 → IGW)
#      │
#   ┌──┴─────────────── VPC 10.0.0.0/16 ───────────────────┐
#   │ public  10.0.0.0/24 (AZ-a)   public  10.0.1.0/24 (AZ-b)│  ← ALB, web sunucusu
#   │ private 10.0.10.0/24 (AZ-a)  private 10.0.11.0/24 (AZ-b)│  ← RDS (internete yolu YOK)
#   └────────────────────────────────────────────────────────┘
#
# Bu aşamadaki kaynakların HİÇBİRİ ücretli değil (VPC, subnet, IGW, route table bedava).

# data = var olanı OKU (resource = yeni KUR). AZ adlarını koda gömmüyoruz:
# "us-east-1a" her hesapta aynı fiziksel bina değil, başka bölgede de yok.
data "aws_availability_zones" "mevcut" {
  state = "available"
  # Local Zone gibi özel bölgeleri dışarıda bırak (onlar ayrıca açılmayı ister)
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  # İlk N AZ'yi al: ["us-east-1a", "us-east-1b"]
  azler = slice(data.aws_availability_zones.mevcut.names, 0, var.az_sayisi)

  # for_each için harita: { "us-east-1a" = 0, "us-east-1b" = 1 }
  # Sayı, CIDR hesabında kullanılacak.
  az_sira = { for i, az in local.azler : az => i }
}

resource "aws_vpc" "ana" {
  cidr_block = var.vpc_cidr
  # İkisi de açık olmalı: RDS'e "xxx.rds.amazonaws.com" gibi bir adla bağlanacağız.
  # Kapalı olsaydı sunucular VPC içindeki DNS adlarını çözemezdi.
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${var.proje}-vpc" }
}

# İnternet kapısı: VPC'nin internete açılan TEK kapısı. Olmasaydı hiçbir şey dışarı çıkamaz/giremezdi.
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.ana.id # bu referans Terraform'a "önce VPC kurulsun" der (bağımlılık)
  tags   = { Name = "${var.proje}-igw" }
}

# ── Subnet'ler ────────────────────────────────────────────────────────────────
# Neden count değil for_each? (rehber C5)
#   count kaynakları SIRA NUMARASIYLA tutar: [0], [1]. Ortadan birini çıkarırsan sonrakiler kayar,
#   Terraform "1 numara değişti" sanıp yanlış subnet'i silip yeniden kurar.
#   for_each ANAHTARLA tutar: ["us-east-1a"]. Birini çıkarınca sadece o gider.

resource "aws_subnet" "public" {
  for_each = local.az_sira

  vpc_id = aws_vpc.ana.id
  # cidrsubnet("10.0.0.0/16", 8, 0) = "10.0.0.0/24"; (…, 8, 1) = "10.0.1.0/24"
  # Elle string yazmak yerine hesaplatıyoruz: VPC CIDR'ı değişince subnet'ler de doğru kayar.
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, each.value)
  availability_zone = each.key
  # Bu subnet'te açılan sunucu otomatik public IP alsın
  map_public_ip_on_launch = true

  tags = { Name = "${var.proje}-public-${each.key}", Katman = "public" }
}

resource "aws_subnet" "private" {
  for_each = local.az_sira

  vpc_id            = aws_vpc.ana.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, each.value + 10) # 10.0.10.0/24, 10.0.11.0/24
  availability_zone = each.key
  # map_public_ip_on_launch yok (varsayılan false): buradakiler public IP ALMAZ

  tags = { Name = "${var.proje}-private-${each.key}", Katman = "private" }
}

# ── Yönlendirme ───────────────────────────────────────────────────────────────
# Bir subnet'i "public" yapan şey subnet'in kendisi DEĞİL, bağlı olduğu route table'daki
# "0.0.0.0/0 → IGW" satırıdır. Bu satır olmasaydı sunucu public IP alır ama internete ÇIKAMAZDI
# (en klasik "sunucuma bağlanamıyorum" sebebi).

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.ana.id

  route {
    cidr_block = "0.0.0.0/0" # "geri kalan her yer" = internet
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = { Name = "${var.proje}-public-rt" }
}

resource "aws_route_table_association" "public" {
  for_each = aws_subnet.public # her public subnet için bir bağlantı

  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# Private route table: internet satırı YOK. Sadece VPC içi trafik (varsayılan "local" kuralı).
# NAT Gateway KURMUYORUZ: RDS'in internete çıkmasına gerek yok; NAT saatte ~0,045 $ (ayda ~33 $)
# alır, bu projenin en pahalı ve en gereksiz kalemi olurdu.
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.ana.id
  tags   = { Name = "${var.proje}-private-rt" }
}

resource "aws_route_table_association" "private" {
  for_each = aws_subnet.private

  subnet_id      = each.value.id
  route_table_id = aws_route_table.private.id
}
