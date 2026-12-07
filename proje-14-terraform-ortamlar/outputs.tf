output "ortam" {
  value = var.ortam
}

output "site_adresi" {
  value = module.web.site_adresi
}

output "web_sunucular" {
  value = module.web.sunucular
}

output "db_adresi" {
  # Veritabanı kapalıysa module.veritabani boş liste; one() boşsa null, tek elemanlıysa onu döndürür
  value = one(module.veritabani[*].adres)
}
