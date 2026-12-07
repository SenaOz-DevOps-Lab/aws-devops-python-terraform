# Proje 13 — Terraform ile AWS Altyapısı

Bu projede AWS üzerinde küçük ama gerçekçi bir web altyapısını Terraform ile kurdum: iki AZ'ye
yayılmış bir VPC, load balancer arkasında iki web sunucusu ve dışarıya kapalı bir PostgreSQL
veritabanı. Konsoldan tek bir kaynak oluşturmadım; her şey kodla kuruldu ve kodla silindi.
State dosyasını da yerelden S3'e taşıyıp kilitli hale getirdim.

```
İnternet ─80─► ALB (2 AZ) ─80─► web[us-east-1a], web[us-east-1b]   public subnet, sadece ALB'den trafik alır
                                        │ 5432 (sadece web SG'den)
                                        ▼
                               RDS PostgreSQL                       private subnet, internete yolu yok
```

## Dosyalar

| Dosya | Ne yapıyor |
|---|---|
| `providers.tf` | Terraform ve AWS provider sürümlerini sabitliyor; bütün kaynaklara ortak tag'leri (`default_tags`) ekliyor |
| `variables.tf` | Proje adı, bölge, CIDR, AZ sayısı, sunucu tipi. CIDR ve AZ sayısı için `validation` var; hatalı değer plan aşamasında yakalanıyor |
| `network.tf` | VPC, her AZ'de bir public ve bir private subnet (`for_each` + `cidrsubnet`), internet gateway, route table'lar. Maliyet yüzünden NAT Gateway yok |
| `compute.tf` | Security group'lar (ALB → web zinciri, SSH kapalı), Ubuntu 24.04 AMI'si (`data "aws_ami"` ile her seferinde güncel olanı buluyor), her AZ'de bir EC2. IMDSv2 zorunlu |
| `loadbalancer.tf` | Application Load Balancer, target group + health check, port 80 listener |
| `database.tf` | PostgreSQL 17 (RDS), private subnet'lerde, disk şifreli. Ana şifreyi AWS üretip Secrets Manager'da tutuyor; kodda ya da state'te şifre yok |
| `backend.tf` | State'i S3'te tutuyor, `use_lockfile` ile kilitliyor |
| `bootstrap/` | State bucket'ını kuran ayrı küçük proje: versioning, şifreleme, public erişim kapalı, `prevent_destroy` |
| `sablonlar/web.sh.tftpl` | Sunucu açılış scripti: nginx kuruyor ve sayfaya isteği hangi sunucunun, hangi AZ'nin karşıladığını yazıyor |

## Neler yaptım, ne gördüm

**Ağ — kur, sil, tekrar kur.** Önce `-target` ile sadece ağı kurdum (12 kaynak). Sonra VPC'yi
hedefleyerek sildim ve tekrar kurdum. Bütün ağ yarım dakikada gidip geri geldi. Altyapı kodda
olduğu için silmek artık riskli bir iş değil.

**Drift.** VPC'nin `Name` tag'ini CLI'dan elle değiştirdim. `terraform plan` farkı hemen yakaladı
(`"elle-degistirdim" -> "sena-lab-vpc"`) ve apply ile eski haline döndürdü. Birisi konsoldan
bir şeyi değiştirirse bu şekilde ortaya çıkıyor.

**Web + ALB + RDS.** İlk apply'da bir hata aldım: security group açıklamasında kesme işareti
(`ALB'den`) vardı ve AWS bu alanda `'` karakterine izin vermiyor. RDS bu arada oluşmuştu,
web tarafı oluşmamıştı. Açıklamayı düzeltip apply'ı tekrar çalıştırdım; Terraform sadece eksik
kalan kaynakları ekledi. Yarıda kalan bir kurulumun kaldığı yerden devam ettiğini burada gördüm.

Site açıldıktan sonra sayfayı yeniledikçe AZ `us-east-1a` ile `us-east-1b` arasında değişiyordu.
Sonra 1a'daki sunucuyu durdurdum: site kesilmedi, health check o sunucuyu devreden çıkardı ve
bütün istekler 1b'ye gitti. Bu sırada `terraform plan` "No changes" dedi. İlk bakışta şaşırtıcı
ama mantıklı: Terraform kaynağın var olup olmadığını yönetiyor, çalışıp çalışmadığını değil.
Durmuş sunucu hâlâ "var". Bunu izlemek monitoring ya da otomasyonun işi (Proje 12).

Veritabanının gerçekten kapalı olduğunu da kontrol ettim: `PubliclyAccessible = False`, adres
private bir IP'ye (`10.0.11.x`) çözülüyor ve kendi bilgisayarımdan 5432 portuna bağlantı
kurulamıyor.

**Remote state ve kilit.** `bootstrap/` ile state bucket'ını kurdum. `terraform plan -destroy`
denediğimde `prevent_destroy` silmeyi engelledi. Sonra `backend.tf`'i ekleyip
`terraform init -migrate-state` ile yerel state'i S3'e taşıdım; plan yine "No changes" verdi.

Kilidi denemek için bir terminalde apply'ı onay ekranında bekletip diğerinde plan çalıştırdım.
İkinci komut `Error acquiring the state lock` ile durdu ve kilidi hangi işlemin tuttuğunu
gösterdi. Bu sırada S3'te `terraform.tfstate.tflock` dosyası oluştu. Eskiden bunun için ayrı bir
DynamoDB tablosu gerekiyordu; Terraform 1.10'dan beri S3 tek başına yetiyor.

**Workspace.** `deneme` adında yeni bir workspace açtım. Plan bütün altyapıyı (29 kaynak)
sıfırdan kurmak istedi, çünkü yeni workspace boş bir state ile başlıyor. S3'te ayrı bir dosya
olarak (`env:/deneme/...`) duruyordu. Apply etmedim: kaynak adları aynı olduğu için çakışırdı.
Ortamları düzgün ayırmayı Proje 14'te farklı bir yöntemle yaptım.

**Temizlik.** `terraform destroy` ile 29 kaynağın hepsi silindi. State bucket'ı duruyor
(maliyeti ayda bir sentin altında, Proje 14 de onu kullanıyor).

## Karşılaştığım küçük tuzaklar

- PowerShell'de `-target=aws_vpc.ana` tırnaksız yazılınca PowerShell noktadan bölüyor ve
  Terraform `Invalid target "aws_vpc"` diyor. Çözüm: `"-target=aws_vpc.ana"`.
- Security group açıklamalarında Türkçe karakter ve `'` kullanılamıyor.
- Değişiklik yoksa `terraform apply` onay sormuyor ve kilidi hemen bırakıyor. Kilit testi için
  bekleyen bir değişiklik olması gerekiyor.

## Çalıştırma

```powershell
cd bootstrap; terraform init; terraform apply; cd ..   # bir kez: state bucket'ı
terraform init
terraform plan
terraform apply
terraform output site_adresi
terraform destroy
```

Hepsi açıkken maliyet saatte yaklaşık 0,08 $ (ALB + 2 EC2 + RDS + public IP'ler), o yüzden her
çalışmayı `terraform destroy` ile kapattım.
