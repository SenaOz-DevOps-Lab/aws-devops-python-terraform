# loadbalancer.tf — AŞAMA 2b: Application Load Balancer (ALB)
#
# Neden ALB? Kullanıcılar tek bir adrese gelir; ALB istekleri sağlıklı sunuculara dağıtır.
# Olmasaydı: kullanıcılar sunucu IP'sine giderdi. Sunucu değişince adres değişir, sunucu ölünce site ölür.
#
#  Kullanıcı ─► Listener :80 ─► Target Group ─► web[us-east-1a], web[us-east-1b]
#                                  (health check: "/" 200 dönüyor mu?)
#
# Ücretli: ≈ 0,0225 $/saat + küçük trafik ücreti. OTURUM SONU: terraform destroy

resource "aws_lb" "web" {
  name               = "${var.proje}-alb" # en fazla 32 karakter
  load_balancer_type = "application"
  internal           = false # internete açık
  security_groups    = [aws_security_group.alb.id]
  # ALB en az 2 AZ'de subnet ister; bu yüzden ağda 2 public subnet açmıştık
  subnets = [for s in aws_subnet.public : s.id]

  tags = { Name = "${var.proje}-alb" }
}

resource "aws_lb_target_group" "web" {
  name     = "${var.proje}-web-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.ana.id

  # Health check: ALB her 15 sn'de "/" ister; 2 kez 200 alırsa sağlıklı, 2 kez alamazsa trafik kesilir.
  # Olmasaydı: bozuk sunucuya da istek gider, kullanıcı hata sayfası görürdü.
  health_check {
    path                = "/"
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  # destroy/apply'ı hızlandırır: sunucu çıkarılırken mevcut bağlantılar için 300 sn yerine 30 sn beklenir
  deregistration_delay = 30
}

resource "aws_lb_target_group_attachment" "web" {
  for_each = aws_instance.web # her sunucu gruba eklensin

  target_group_arn = aws_lb_target_group.web.arn
  target_id        = each.value.id
  port             = 80
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"
  # Gerçek hayatta 443 (HTTPS) + sertifika olur; sertifika için alan adı gerekir, bu projede yok.

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}
