# Proje 14 — Çoklu Ortam ve GitHub Actions ile Terraform

Proje 13'teki altyapı yeniden kullanılabilir modüllere bölündü. Aynı kod yalnızca değişken
dosyası değiştirilerek dev, test ve prod ortamlarını kurar. Her ortamın ayrı bir state dosyası
var. Değişiklikler GitHub Actions'ta otomatik olarak planlanır ve onaydan sonra uygulanır;
GitHub AWS'ye kalıcı bir anahtar olmadan, OIDC ile erişir.

```
main.tf ─► module "ag"          VPC, subnet'ler, route table'lar
        ─► module "web"         security group'lar, EC2, ALB
        ─► module "veritabani"  RDS (yalnızca veritabani_acik = true ise)

envs/dev.tfvars   + envs/dev.s3.tfbackend   → s3://.../proje-14/dev/terraform.tfstate
envs/test.tfvars  + envs/test.s3.tfbackend  → s3://.../proje-14/test/terraform.tfstate
envs/prod.tfvars  + envs/prod.s3.tfbackend  → s3://.../proje-14/prod/terraform.tfstate
```

| | dev | test | prod |
|---|---|---|---|
| VPC | 10.1.0.0/16 | 10.2.0.0/16 | 10.3.0.0/16 |
| Web sunucusu | 1 × t3.micro | 2 × t3.micro | 2 × t3.small |
| Veritabanı | yok | yok | RDS, Multi-AZ, 7 gün yedek |
| Kaynak sayısı | 23 | 25 | 29 |

## Dosyalar

| Yol | İçerik |
|---|---|
| `main.tf` | Üç modülü birbirine bağlar; bir modülün çıktısı diğerinin girdisi olur |
| `variables.tf` | Ortamdan ortama değişen her şey; `ortam` yalnızca dev / test / prod kabul eder |
| `providers.tf` | Kısmi S3 backend tanımı, `Ortam` tag'i dahil ortak tag'ler |
| `modules/ag`, `modules/web`, `modules/veritabani` | Yeniden kullanılabilir modüller |
| `envs/*.tfvars` | Ortam değerleri (CIDR, sunucu tipi ve sayısı, veritabanı) |
| `envs/*.s3.tfbackend` | Her ortamın state dosyasının yolu |
| `ortam.ps1` | State ve değişken dosyasını aynı ortam adından seçen yardımcı script |
| `github-oidc/` | GitHub Actions'ın üstlendiği IAM rolü ve OIDC sağlayıcısı |
| `../.github/workflows/terraform-proje-14.yml` | CI/CD iş akışı |

## Tasarım kararları

### Modüller
Ağ, web ve veritabanı ayrı modüllerde; ortamlar aynı modülleri farklı değerlerle çağırır.
Her ortam için kodu kopyalamak, bir düzeltmenin üç yerde ayrı ayrı yapılmasını gerektirirdi ve
ortamlar zamanla farkında olunmadan birbirinden ayrışırdı. Modüller arası bağ açık:
`module.ag`'nin subnet çıktıları `module.web`'e girdi olarak verilir.

### Ortam adı kaynak adlarında
Bütün kaynak adları `sena-lab-<ortam>-...` biçiminde. Proje 13'teki workspace denemesinde
görüldüğü gibi, ad ortam içermezse iki ortam aynı hesapta çakışır (`sena-lab-alb` zaten var).

### Ayrı state, workspace değil
Her ortamın state'i S3'te ayrı bir yolda. Backend tanımı kısmi bırakıldı; yol
`envs/<ortam>.s3.tfbackend` dosyasından gelir. Workspace'te aktif ortam komutta görünmez ve
"dev sanıp prod'da çalışmak" en sık yapılan hatadır. Ayrı state ile bir ortamdaki hata ya da
`destroy` diğer ortamların state'ine dokunamaz. Test edildi: test ortamı silinirken dev
çalışmaya devam etti.

### `ortam.ps1`
Script, backend dosyasını ve değişken dosyasını tek bir parametreden (`dev`, `test`, `prod`)
seçer. Bu iki dosya elle ayrı ayrı verilseydi dev state'i ile test değişkenlerini birleştirmek
mümkün olurdu; Terraform bu durumda dev'deki kaynakların adlarını değiştirmek, yani onları silip
yeniden oluşturmak isterdi.

### Ortama göre koşullu kaynak
Veritabanı modülü `count = var.veritabani_acik ? 1 : 0` ile yalnızca prod'da oluşturulur. Prod'da
`multi_az = true` ve 7 günlük yedek var; diğer ortamlarda maliyet yüzünden kapalı. Böylece
ortamlar arasındaki farklar kodda değil, değişken dosyalarında görünür.

### Doğrulama kuralları
`ortam` değişkeni yalnızca üç değeri kabul eder. Web modülü kaynak adının uzunluğunu kontrol eder,
çünkü ALB ve target group adları 32 karakterle sınırlı. Bu kontrol olmasaydı uzun bir proje adı
ancak apply sırasında AWS hatasıyla fark edilirdi.

### GitHub Actions iş akışı
- **Pull request:** `fmt -check`, `validate` ve `plan` çalışır; plan çıktısı çalışmanın özet
  sayfasına yazılır. Değişiklik birleştirilmeden önce altyapıya ne olacağı görülür.
- **`main`'e birleştirme:** plan tekrar alınır, ardından `apply` çalışır.
- **Elle tetikleme:** `plan`, `apply` veya `destroy` seçilebilir.
- **`concurrency`:** Aynı anda tek Terraform işi çalışır. State kilidine ek bir güvence;
  iki birleştirme art arda yapıldığında işler sıraya girer.

### Onaylı apply (`environment: dev`)
`apply` ve `destroy` işleri `dev` environment'ına bağlı ve bu environment onay gerektiriyor.
İş, onay verilene kadar "Waiting for review" durumunda bekler. Onay olmasaydı `main`'e giren her
değişiklik, kimse sonucu görmeden doğrudan AWS'ye uygulanırdı.

### OIDC ile anahtarsız erişim
GitHub her çalışmada imzalı bir kimlik jetonu üretir; AWS bu jetonu doğrulayıp yaklaşık bir
saatlik geçici kimlik verir. GitHub'da saklanan tek değer rolün ARN'i, bu da gizli bir bilgi
değil. Erişim anahtarı secret olarak saklansaydı süresiz geçerli olurdu; log'a sızması ya da
yanlış kişinin eline geçmesi, anahtar elle silinene kadar hesaba erişim demekti.

### Rolün güven politikası
Rol yalnızca bu reponun pull request'leri, `main` dalı ve `dev` environment'ı tarafından
üstlenilebilir (`sub` koşulu). Bu koşul olmasaydı GitHub'daki herhangi bir repo aynı rolü
üstlenebilirdi; OIDC kurulumlarında en sık görülen güvenlik hatası budur. Repo adı da bu koşulun
parçası olduğu için ad değişirse rol de güncellenmelidir.

GitHub artık `sub` alanına org ve repo adının yanında değişmeyen sayısal ID'lerini de yazıyor
(`repo:<org>@<org-id>/<repo>@<repo-id>:...`). İlk denemede yalnızca ad içeren koşul eşleşmedi ve
AWS `Not authorized to perform sts:AssumeRoleWithWebIdentity` döndü; jetonun gerçek `sub` değeri
CloudTrail'deki reddedilen istekten okunup koşula eklendi. ID'li biçim daha güvenli: silinen bir
repo adı başka biri tarafından alınsa bile ID'ler farklı olacağı için rol üstlenilemez.

### Rolün yetkileri
Rol EC2 tarafında geniş yetkiye sahip (`AmazonEC2FullAccess`), ancak state bucket'ında yalnızca
`proje-14/` altını okuyup yazabilir; Proje 13'ün state'ine erişemez. Gerçek bir ortamda EC2
yetkisi de tag koşullarıyla daraltılır.

## Çalıştırma

```powershell
.\ortam.ps1 dev plan
.\ortam.ps1 dev apply
.\ortam.ps1 test apply
.\ortam.ps1 prod plan        # prod yalnızca planlandı
.\ortam.ps1 test destroy
.\ortam.ps1 dev output
```

CI kurulumu (bir kez):

```powershell
cd github-oidc
terraform init
terraform apply
terraform output -raw rol_arn   # GitHub'da AWS_ROLE_ARN secret'ı olarak kaydedilir
```

GitHub tarafında `AWS_ROLE_ARN` repository secret'ı ve onay gerektiren `dev` environment'ı
tanımlanır. Ortam GitHub Actions üzerinden `Run workflow → destroy` ile kapatılabilir.

## Maliyet

dev saatte yaklaşık 0,05 $, test yaklaşık 0,07 $ (ALB, sunucular ve public IPv4 adresleri). Prod (Multi-AZ RDS dahil) maliyeti nedeniyle
yalnızca planlandı, kurulmadı. OIDC rolü ve sağlayıcısı ücretsiz.
