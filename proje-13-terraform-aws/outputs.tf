# outputs.tf — apply bittiğinde ekrana yazılan sonuçlar.
# Ayrıca Aşama 5'te modüller arasında veri taşımanın tek yolu bu olacak.
# Tekrar görmek için: terraform output

output "vpc_id" {
  description = "VPC kimliği"
  value       = aws_vpc.ana.id
}

output "azler" {
  description = "Kullanılan Availability Zone'lar"
  value       = local.azler
}

output "public_subnet_idler" {
  description = "Public subnet ID'leri (AZ sırasıyla)"
  value       = [for s in aws_subnet.public : s.id]
}

output "private_subnet_idler" {
  description = "Private subnet ID'leri (AZ sırasıyla)"
  value       = [for s in aws_subnet.private : s.id]
}

output "site_adresi" {
  description = "Tarayıcıda aç (sunucular hazır olunca, ~2-3 dk)"
  value       = "http://${aws_lb.web.dns_name}"
}

output "web_sunucular" {
  description = "AZ -> sunucu ID"
  value       = { for az, s in aws_instance.web : az => s.id }
}
