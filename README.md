# AWS DevOps: Python Otomasyonu + Terraform

AWS üzerinde iki tamamlayıcı yaklaşım:

- **Python (boto3):** Çalışan kaynaklar üzerinde iş yapmak ve karar vermek
  ("CPU yüksekse yedek al ve haber ver").
- **Terraform:** Altyapıyı kodla tanımlamak, kurmak ve silmek
  ("şu VPC, şu sunucular, şu veritabanı olsun").

| Klasör | Proje | İçerik |
|---|---|---|
| [`proje-12-python-boto3/`](proje-12-python-boto3/) | AWS Otomasyonu | Tag'e göre EC2 durdur/başlat, S3 araçları, EBS yedek alma/temizleme, CloudWatch CPU izleyici + SNS e-posta, en az yetki IAM politikası |
| [`proje-13-terraform-aws/`](proje-13-terraform-aws/) | Terraform Altyapısı | VPC, public/private subnet, EC2 + ALB, RDS PostgreSQL; S3 remote state, kilit, workspace |
| [`proje-14-terraform-ortamlar/`](proje-14-terraform-ortamlar/) | Çoklu Ortam + CI/CD | Modüller (ag, web, veritabani), dev/test/prod için ayrı state ve değişkenler, GitHub Actions + OIDC ile onaylı apply |

> Ortak kurallar: koda anahtar yazılmaz (kimlik `aws login` / IAM rolünden), bütün kaynaklar
> tag'lidir, geri alınamayan işlemler varsayılan olarak kapalıdır ve her çalışma oturumu
> `destroy` / temizlikle biter. Bölge: `us-east-1`.
