# Proje 13 — Terraform ile AWS Altyapısı

İki Availability Zone'a yayılmış bir web altyapısı: VPC, load balancer arkasında iki web
sunucusu ve dışarıdan erişilemeyen bir PostgreSQL veritabanı. Bütün kaynaklar Terraform ile
oluşturulur ve silinir; state S3'te kilitli olarak tutulur.

```
İnternet ─80─► ALB (2 AZ) ─80─► web[us-east-1a], web[us-east-1b]   public subnet, yalnızca ALB'den trafik
                                        │ 5432 (yalnızca web SG'den)
                                        ▼
                               RDS PostgreSQL                       private subnet, internete yolu yok
```

## Dosyalar

| Dosya | İçerik |
|---|---|
| `providers.tf` | Terraform ve provider sürüm kısıtları, ortak tag'ler |
| `variables.tf` | Proje adı, bölge, CIDR, AZ sayısı, sunucu tipi ve doğrulama kuralları |
| `network.tf` | VPC, public ve private subnet'ler, internet gateway, route table'lar |
| `compute.tf` | Security group'lar, AMI seçimi, web sunucuları |
| `loadbalancer.tf` | Application Load Balancer, target group, health check, listener |
| `database.tf` | RDS PostgreSQL, subnet group, veritabanı security group'u |
| `outputs.tf` | Site adresi, sunucu ID'leri, veritabanı adresi gibi çıktılar |
| `backend.tf` | S3 remote state ve kilit ayarı |
| `bootstrap/` | State bucket'ını oluşturan ayrı yapılandırma |
| `sablonlar/web.sh.tftpl` | Sunucu açılış scripti (nginx ve isteği karşılayan sunucu bilgisi) |

## Tasarım kararları

### Sürüm kısıtları
`required_version` ve provider için `~> 6.0` tanımlı, kullanılan sürümler `.terraform.lock.hcl`
ile sabitlenmiş. Bu olmadan farklı bir makinede ya da CI'da daha yeni bir provider inebilir ve
aynı kod farklı bir plan üretebilir.

### `default_tags`
Proje ve yönetim bilgisi her kaynağa provider seviyesinde eklenir. Tek tek eklemek unutulmaya
açıktır; tag'siz kaynaklar maliyet raporlarında sahipsiz görünür ve temizlikte gözden kaçar.

### `variables` ve `validation`
CIDR ve AZ sayısı doğrulanır. ALB ve RDS en az iki AZ istediği için `az_sayisi = 1` plan
aşamasında reddedilir. Doğrulama olmasaydı hata ancak apply sırasında, kaynakların bir kısmı
oluşturulmuşken AWS'den dönerdi.

### `for_each` ve `cidrsubnet`
Subnet'ler AZ listesi üzerinden `for_each` ile oluşturulur, adresleri `cidrsubnet` ile hesaplanır.
Kaynaklar AZ adıyla anahtarlandığı için listeye AZ eklemek ya da çıkarmak yalnızca ilgili
subnet'i etkiler. `count` kullanılsaydı kaynaklar sıra numarasıyla tutulurdu; ortadan bir
eleman çıkınca sonrakilerin hepsi kayar ve Terraform onları silip yeniden oluşturmak isterdi.

### Data source ile AZ ve AMI
AZ listesi ve Ubuntu 24.04 AMI'si sabit yazılmak yerine AWS'den sorgulanır. AMI ID'leri bölgeye
göre değişir ve eskir; sabit bir ID başka bölgede çalışmaz, aynı bölgede de zamanla güvenlik
güncellemesi almamış bir imaj kullanılmasına yol açar.

### NAT Gateway yok
Private subnet'teki tek kaynak RDS ve onun internete çıkması gerekmiyor. NAT Gateway kullanılsaydı
saatlik ücretiyle bu altyapının en pahalı kalemi olurdu.

### Security group zinciri
İnternetten yalnızca ALB'ye 80 portu açık. Web sunucuları yalnızca ALB'nin security group'undan,
veritabanı yalnızca web sunucularının security group'undan trafik kabul eder. Kurallar IP adresi
yerine security group'a referans verdiği için sunucular değişse de geçerliliğini korur. SSH açık
değil. Sunucular doğrudan internete açık olsaydı load balancer atlanarak erişilebilir, saldırı
yüzeyi de sunucu sayısı kadar büyürdü.

### Security group kuralları ayrı kaynak
Kurallar `aws_vpc_security_group_ingress_rule` / `egress_rule` ile ayrı kaynaklar olarak tanımlı.
Satır içi `ingress {}` blokları ile ayrı kural kaynaklarının karışık kullanımı Terraform'da
kuralların birbirini ezmesine ve her plan'da sahte farklar görünmesine yol açar.

### IMDSv2 zorunlu
Sunucuların metadata servisine yalnızca token ile erişilebilir (`http_tokens = "required"`).
IMDSv1 açık kalsaydı uygulamadaki bir SSRF açığı ile sunucunun IAM kimlik bilgileri okunabilirdi.

### `templatefile` ve `user_data_replace_on_change`
Açılış scripti ayrı bir şablon dosyasında. Script değişirse sunucu yeniden oluşturulur. Bu ayar
olmasaydı user data yalnızca ilk açılışta çalıştığı için değişiklik mevcut sunuculara hiç
yansımaz ve kodla gerçek durum ayrışırdı.

### Load balancer ve health check
ALB istekleri iki AZ'deki sunuculara dağıtır, health check sağlıksız sunucuyu devreden çıkarır.
Test edildi: bir sunucu durdurulduğunda site kesilmeden tüm istekler diğer AZ'ye yönlendi.
Tek sunucu ve doğrudan IP ile o sunucu durduğu anda site de dururdu. `deregistration_delay`
30 saniyeye indirildi; varsayılan 300 saniye, her güncellemede gereksiz bekleme demekti.

### RDS
Veritabanı private subnet'te, `publicly_accessible = false`, disk şifreli. Ana kullanıcı şifresini
AWS üretir ve Secrets Manager'da saklar (`manage_master_user_password`); şifre ne kodda ne de
state dosyasında bulunur. Test edildi: adres private IP'ye çözülüyor ve dışarıdan 5432 portuna
bağlantı kurulamıyor. Şifre değişken olarak verilseydi state dosyasına düz metin olarak
yazılırdı. `skip_final_snapshot` ve `backup_retention_period = 0` laboratuvar ortamı için
seçildi; üretimde ikisi de tersine çevrilir.

### Remote state (S3) ve kilit
State yerel dosya yerine S3'te. Yerel state yalnızca bir makinede bulunur, kaybolursa Terraform
mevcut kaynakları tanıyamaz ve aynı kaynakları ikinci kez oluşturmaya çalışır; ekipte de
herkes farklı bir state ile çalışmış olur. `use_lockfile = true` ile aynı anda tek işlem
yapılabilir. Test edildi: bir apply onay beklerken ikinci bir plan `Error acquiring the state
lock` ile durdu. Kilit olmasaydı iki eşzamanlı apply state'i bozabilirdi. Terraform 1.10'dan
önce bu kilit için ayrı bir DynamoDB tablosu gerekiyordu.

### State bucket'ı için ayrı `bootstrap`
State'i tutacak bucket, state'i o bucket'ta olan yapılandırmayla oluşturulamaz. Bu yüzden ayrı ve
küçük bir yapılandırma. Bucket'ta versioning (bozulan state'in önceki sürümüne dönebilmek için),
şifreleme, public erişim engeli ve `prevent_destroy` var. `prevent_destroy` test edildi: silme
planı hata ile reddedildi. Bu bucket yanlışlıkla silinseydi bütün projelerin state'i giderdi.

### Workspace değil, ayrı state
Workspace denendi: yeni workspace boş state ile başlar ve S3'te ayrı bir dosyada (`env:/...`)
tutulur. Ancak kaynak adları ortam içermediği için ikinci bir workspace'te apply çakışırdı;
ayrıca hangi workspace'te olunduğu komutta görünmez. Ortam ayrımı Proje 14'te ayrı state ve
değişken dosyalarıyla yapıldı.

## Test sırasında görülenler

- **Drift:** VPC'nin tag'i CLI'dan elle değiştirildi; `terraform plan` farkı yakaladı ve apply
  eski haline döndürdü.
- **Kaynağın varlığı ile durumu farklı şeyler:** Durdurulan sunucu için plan "No changes" verdi.
  Terraform kaynağın var olup olmadığını yönetir, çalışıp çalışmadığını izlemez; bu izleme ve
  otomasyonun işidir (Proje 12).
- **Yarıda kalan apply:** Security group açıklamasındaki `'` karakterini AWS reddetti; RDS
  oluşmuş, web tarafı oluşmamıştı. Açıklama düzeltildikten sonra apply yalnızca eksik kaynakları
  ekledi.
- **PowerShell:** `-target=aws_vpc.ana` tırnaksız yazıldığında PowerShell noktadan bölüyor;
  `"-target=aws_vpc.ana"` şeklinde yazılmalı.

## Çalıştırma

```powershell
cd bootstrap; terraform init; terraform apply; cd ..   # bir kez: state bucket'ı
terraform init
terraform plan
terraform apply
terraform output site_adresi
terraform destroy
```

## Maliyet

Bütün kaynaklar açıkken saatte yaklaşık 0,08 $ (ALB, iki EC2, RDS, public IPv4 adresleri).
Her çalışma `terraform destroy` ile kapatıldı. State bucket'ının maliyeti ayda bir sentin altında.
