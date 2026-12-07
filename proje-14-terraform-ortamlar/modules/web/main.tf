# modules/web — ALB + web sunucuları + güvenlik grupları (Proje 13 compute.tf + loadbalancer.tf).
# Ortama göre değişen: sunucu sayısı ve boyutu (dev'de 1 küçük, prod'da 2 büyük).

resource "aws_security_group" "alb" {
  name        = "${var.ad}-alb-sg"
  description = "ALB: internetten HTTP"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.ad}-alb-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "alb_cikis" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_security_group" "web" {
  name        = "${var.ad}-web-sg"
  description = "Web: sadece ALB uzerinden HTTP"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.ad}-web-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "web_http_albden" {
  security_group_id            = aws_security_group.web.id
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

resource "aws_vpc_security_group_egress_rule" "web_cikis" {
  security_group_id = aws_security_group.web.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

locals {
  # İlk N AZ'yi seç: sunucu_sayisi = 1 -> sadece us-east-1a; 2 -> 1a ve 1b.
  # Anahtarlar (AZ adları) plan anında bilinir; for_each bunu şart koşar.
  sunucu_azleri = {
    for az in slice(sort(keys(var.subnetler)), 0, var.sunucu_sayisi) : az => var.subnetler[az]
  }
}

resource "aws_instance" "web" {
  for_each = local.sunucu_azleri

  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  subnet_id                   = each.value
  vpc_security_group_ids      = [aws_security_group.web.id]
  user_data                   = templatefile("${path.module}/web.sh.tftpl", { baslik = var.baslik })
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  tags = { Name = "${var.ad}-web-${each.key}" }
}

resource "aws_lb" "web" {
  name               = "${var.ad}-alb"
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = values(var.subnetler) # ALB her zaman 2 AZ'de (sunucu 1 tane olsa bile)
  tags               = { Name = "${var.ad}-alb" }
}

resource "aws_lb_target_group" "web" {
  name                 = "${var.ad}-web-tg"
  port                 = 80
  protocol             = "HTTP"
  vpc_id               = var.vpc_id
  deregistration_delay = 30

  health_check {
    path                = "/"
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}

resource "aws_lb_target_group_attachment" "web" {
  for_each         = aws_instance.web
  target_group_arn = aws_lb_target_group.web.arn
  target_id        = each.value.id
  port             = 80
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}
