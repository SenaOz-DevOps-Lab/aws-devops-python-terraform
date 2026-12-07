# compute.tf — AŞAMA 2a: Güvenlik grupları + web sunucuları (her AZ'de bir tane)
#
#  İnternet ──80──► [ALB SG] ──80──► [Web SG] ──► EC2 (nginx)
#                    herkese açık     SADECE ALB'den
#
# Ücretli: t3.micro ≈ 0,0104 $/saat × 2 + public IPv4 ≈ 0,005 $/saat × 2

# ── Güvenlik grupları (sunucu seviyesinde güvenlik duvarı) ──────────────────────
# Kuralları grubun İÇİNE (inline ingress/egress) değil AYRI kaynak olarak yazıyoruz.
# Neden? AWS provider'ın önerdiği yol bu: inline kurallar ile ayrı kurallar karışınca
# Terraform her plan'da birbirinin kuralını silip ekler. Ayrıca bir SG'den diğerine
# referans vermek (ALB -> web) ayrı kurallarla döngüye girmeden yazılabiliyor.

resource "aws_security_group" "alb" {
  name        = "${var.proje}-alb-sg"
  description = "ALB: internetten HTTP"
  vpc_id      = aws_vpc.ana.id
  tags        = { Name = "${var.proje}-alb-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "Internetten HTTP"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "alb_cikis" {
  security_group_id = aws_security_group.alb.id
  description       = "ALB sunuculara istek iletebilsin"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1" # tüm protokoller
}

resource "aws_security_group" "web" {
  name        = "${var.proje}-web-sg"
  description = "Web: sadece ALB uzerinden HTTP"
  vpc_id      = aws_vpc.ana.id
  tags        = { Name = "${var.proje}-web-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "web_http_albden" {
  security_group_id = aws_security_group.web.id
  description       = "Sadece ALB uzerinden HTTP"
  # IP değil GRUP referansı: "ALB SG'sindeki her şeyden gelen". ALB'nin IP'leri değişse de kural bozulmaz.
  # 0.0.0.0/0 yazsaydık kullanıcılar ALB'yi atlayıp sunucuya doğrudan gidebilirdi.
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

# SSH (22) kuralı BİLEREK YOK. Bu sunuculara elle girmeye ihtiyacımız yok: kurulumu user_data yapıyor,
# sorun olursa `aws ec2 get-console-output` ile log okunuyor. Açık olmayan kapı saldırıya da açık değildir.

resource "aws_vpc_security_group_egress_rule" "web_cikis" {
  security_group_id = aws_security_group.web.id
  description       = "apt ile paket indirebilsin"
  # Terraform, AWS'nin varsayılan "her yere çıkış" kuralını SİLER. Bu kural olmasaydı
  # sunucu apt-get yapamaz, nginx kurulmaz, ALB "unhealthy" derdi.
  cidr_ipv4   = "0.0.0.0/0"
  ip_protocol = "-1"
}

# ── Sunucu imajı (AMI) ─────────────────────────────────────────────────────────
# AMI ID'si bölgeye ve tarihe göre değişir; elle yazsaydık bir gün "InvalidAMIID.NotFound".
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical'ın resmi hesabı (sahte imajlara karşı)

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

# ── Web sunucuları: her public subnet'te (= her AZ'de) bir tane ───────────────
resource "aws_instance" "web" {
  for_each = aws_subnet.public

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = each.value.id
  vpc_security_group_ids = [aws_security_group.web.id]

  # Şablon dosyasındaki ${proje} yerine değişkenin değerini koyar
  user_data = templatefile("${path.module}/sablonlar/web.sh.tftpl", { proje = var.proje })
  # user_data sadece İLK açılışta çalışır. Değiştirirsek sunucu yeniden kurulsun ki değişiklik uygulansın.
  # false olsaydı: script'i değiştirirdin, plan "değişti" der ama sunucuda hiçbir şey olmazdı.
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required" # sadece IMDSv2 (jetonlu) — şablondaki açıklamaya bak
  }

  tags = { Name = "${var.proje}-web-${each.key}" }
}
