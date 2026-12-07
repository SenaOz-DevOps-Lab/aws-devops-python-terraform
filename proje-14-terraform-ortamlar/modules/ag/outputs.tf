# Modülün ÇIKTILARI. Kök main.tf bunlara module.ag.<ad> diye ulaşır.
# En sık hata: output'u yazmayı unutup "module.ag.X does not exist" almak.

output "vpc_id" {
  value = aws_vpc.ana.id
}

# Harita olarak veriyoruz: { "us-east-1a" = "subnet-...", ... }
# Neden liste değil? Web modülü bununla for_each yapacak; for_each ANAHTARLARI plan anında
# bilinmeli. AZ adları bilinir, subnet ID'leri (henüz kurulmadıkları için) bilinmez.
output "public_subnetler" {
  value = { for az, s in aws_subnet.public : az => s.id }
}

output "private_subnetler" {
  value = { for az, s in aws_subnet.private : az => s.id }
}
