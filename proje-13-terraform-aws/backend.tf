# backend.tf — AŞAMA 4: State'i bilgisayardan S3'e taşı.
# Bu dosya ".sonra" uzantısıyla duruyor çünkü bucket henüz yok (tavuk-yumurta).
# Part 4'te bootstrap kurulunca adı "backend.tf" yapılacak.
#
# Neden remote state?
#   - Bilgisayarın bozulsa da state kaybolmaz (S3 + versioning = eski sürüme dönülebilir).
#   - Proje 14'te GitHub Actions da AYNI state'i görür (runner'ın diski her seferinde silinir).
#   - Kilit: iki kişi/iki iş aynı anda apply yapamaz.
#
# Backend bloğunda var.xxx KULLANILAMAZ: Terraform backend'i değişkenlerden ÖNCE okur.

terraform {
  backend "s3" {
    bucket  = "sena-lab-tfstate-20261207"
    key     = "proje-13/terraform.tfstate" # bucket içindeki dosya yolu
    region  = "us-east-1"
    encrypt = true

    # Kilit: S3'e "terraform.tfstate.tflock" dosyası yazılır; varken ikinci apply bekler/hata verir.
    # Eski yöntem DynamoDB tablosuydu (dynamodb_table = "..."); Terraform 1.10+ ile gerek kalmadı.
    use_lockfile = true
  }
}
