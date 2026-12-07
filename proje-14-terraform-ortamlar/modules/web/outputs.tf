output "site_adresi" {
  value = "http://${aws_lb.web.dns_name}"
}

output "sunucular" {
  value = { for az, s in aws_instance.web : az => s.id }
}

# Veritabanı modülü "sadece web sunucularından gelsin" kuralı için bu grubun ID'sine ihtiyaç duyar
output "web_sg_id" {
  value = aws_security_group.web.id
}
