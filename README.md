# AWS DevOps: Python Otomasyonu ve Terraform

AWS üzerinde birbirini tamamlayan iki yaklaşım:

- **Terraform** altyapının ne olması gerektiğini tanımlar: hangi ağ, hangi sunucular, hangi
  veritabanı. Kaynakları oluşturur, değiştirir ve siler.
- **Python (boto3)** çalışan altyapı üzerinde karar verip iş yapar: CPU yükseldiyse yedek al ve
  haber ver, dev sunucularını mesai dışında durdur.

Terraform bir kaynağın var olup olmadığını yönetir, çalışıp çalışmadığını izlemez. Python
otomasyonu da altyapıyı kurmak için uygun değildir; neyin oluşturulduğunu kalıcı olarak takip
etmez. Bu yüzden ikisi birlikte kullanıldı.

| Klasör | Proje | İçerik |
|---|---|---|
| [`proje-12-python-boto3/`](proje-12-python-boto3/) | AWS otomasyonu | Tag'e göre EC2 yönetimi, S3 araçları, EBS yedekleme ve temizleme, CloudWatch tabanlı CPU izleyici ve SNS bildirimi, tag koşullu en az yetki IAM politikası |
| [`proje-13-terraform-aws/`](proje-13-terraform-aws/) | Terraform altyapısı | VPC, public ve private subnet'ler, ALB arkasında EC2, private RDS PostgreSQL, S3 remote state ve kilit |
| [`proje-14-terraform-ortamlar/`](proje-14-terraform-ortamlar/) | Çoklu ortam ve CI/CD | Modüller, dev / test / prod için ayrı state ve değişkenler, GitHub Actions ile onaylı apply, OIDC ile anahtarsız erişim |

## Ortak ilkeler

- **Koda anahtar yazılmaz.** Kimlik `aws login`, profil, IAM rolü ya da OIDC üzerinden gelir.
- **Bütün kaynaklar tag'lidir.** Maliyet takibi, hedefleme ve temizlik tag'lere dayanır.
- **Geri alınamaz işlemler varsayılan olarak kapalıdır.** Silme açıkça istenmedikçe yapılmaz.
- **Her çalışma temizlikle biter.** Test kaynakları iş bitince silinir.
- **Bölge:** `us-east-1`.
