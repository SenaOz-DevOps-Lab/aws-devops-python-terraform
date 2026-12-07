# Proje 12 — Python ve boto3 ile AWS Otomasyonu

Çalışan AWS kaynakları üzerinde tekrar eden işleri yapan küçük komut satırı araçları:
sunucuları tag'e göre durdurup başlatmak, S3 işlemleri, EBS yedeklerini almak ve temizlemek,
CPU kullanımı eşiği aştığında otomatik yedek alıp e-posta ile haber vermek.

```
            ┌────────────────────── yerel makine ──────────────────────┐
            │ ec2_control.py   s3_tools.py   snapshots.py              │
            │ cpu_watcher.py ── periyodik ──┐                           │
            └───────────────────────────────┼───────────────────────────┘
                                            │ boto3 (HTTPS, AWS API)
     ┌──────────────┬───────────────────────┼────────────────┬──────────────┐
     ▼              ▼                       ▼                ▼              ▼
  EC2 (tag'li)   CloudWatch             EBS snapshot        S3            SNS ──► e-posta
  start / stop   CPU metriği            al / temizle        dosyalar      bildirim
```

## Dosyalar

| Dosya | Görevi |
|---|---|
| `ortak.py` | Bütün scriptlerin paylaştığı parçalar: argümanlar, AWS oturumu, loglama, hata yakalama |
| `kimim.py` | Hangi kimlikle ve hangi bölgeye bağlanıldığını gösterir |
| `ec2_control.py` | `Env` tag'ine göre sunucuları listeler, durdurur, başlatır |
| `s3_tools.py` | Bucket oluşturma, dosya yükleme, indirme, listeleme |
| `snapshots.py` | EBS yedeği alma, listeleme ve eski yedekleri temizleme |
| `cpu_watcher.py` | CPU eşiği aşılınca yedek alır ve SNS ile bildirim gönderir |
| `iam/otomasyon-policy.json` | Scriptlere özel, tag koşullu en az yetki politikası |
| `test-sunucu-userdata.sh` | Test sunucusunda CPU'yu yapay olarak yükselten açılış scripti |

## Tasarım kararları

### Kimlik bilgisi kodda değil
boto3 kimliği kendisi bulur: `aws login` oturumu, `--profile` ile seçilen profil ya da
sunucudaki IAM rolü. Kodun hiçbir yerinde erişim anahtarı yok.
Anahtar koda yazılsaydı repo ile birlikte GitHub'a giderdi. Açık bir repoda bu tür anahtarlar
dakikalar içinde otomatik botlarca bulunup kötüye kullanılır.

### Ortak modül (`ortak.py`)
Argüman okuma, oturum açma, loglama ve hata yönetimi tek yerde. Her script sadece kendi işini
yapıyor. Bu parçalar her dosyaya kopyalansaydı bir değişiklik altı dosyada ayrı ayrı yapılmak
zorunda kalırdı ve er geç birinde unutulurdu.

### Tag ile hedefleme
Scriptler kaynakları adıyla değil tag'iyle seçer (`Env=dev`, `Role=yolo`). Böylece aynı script
yeni eklenen sunucuları da kendiliğinden kapsar ve tag'i olmayan bir kaynağa dokunmaz.
Tag'siz çalışan bir "hepsini durdur" komutu, hesaptaki üretim sunucularını da durdurabilirdi.

### `DryRun`
Durdurma ve başlatma işlemleri önce `DryRun=True` ile denenir. AWS işlemi yapmadan sadece yetki
olup olmadığını söyler. `--dry-run` parametresi ile işlem tamamen bu modda çalıştırılabilir.
Bu adım olmasaydı yetki hatası ancak işlemin ortasında, bazı sunucular durmuşken bazıları
durmamışken ortaya çıkabilirdi.

### Waiter
`stop` ve `start` komutları API çağrısından hemen sonra dönmez; sunucunun gerçekten `stopped`
ya da `running` durumuna geçmesini bekler. Waiter kullanılmasaydı script "tamam" dediğinde
sunucu hâlâ `stopping` durumunda olabilirdi ve ardından gelen bir işlem (örneğin yedek alma)
yanlış duruma göre çalışırdı.

### Idempotency
Script iki kez çalıştırıldığında zarar vermez: zaten durmuş sunucu atlanır, son bir saatte
alınmış yedek tekrar alınmaz. Zamanlanmış ya da tekrar denenen işlerde bu şart; aksi halde her
tekrar yeni bir yedek ve yeni bir maliyet demekti.

### Paginator
AWS listeleri sayfa sayfa döner. Paginator bütün sayfaları dolaşır. Kullanılmasaydı ilk sayfadan
sonrası sessizce atlanırdı; birkaç sunucuyla fark edilmez, yüzlerce kaynakta eksik iş yapılırdı.

### Geri alınamaz işlemler kapalı
`terminate` hiç eklenmedi. `snapshots.py temizle` varsayılan olarak sadece silinecekleri listeler,
gerçekten silmek için `--sil` gerekir. Silmeye yalnızca script'in kendi aldığı
(`Olusturan=otomasyon` tag'li) yedekler dahildir. Yanlış bir parametre böylece veri kaybına
değil, bir listeye dönüşür.

### Okunur hata mesajları
`ClientError` ve `BotoCoreError` yakalanıp tek satırlık açıklamaya çevrilir, script sıfırdan
farklı bir çıkış koduyla biter. Yakalanmasaydı kullanıcı uzun bir Python traceback'i görürdü;
çıkış kodu olmadan da script'i çağıran bir otomasyon hatayı fark edemezdi.

### S3'te bölge kontrolü
`s3_tools.py olustur`, bucket zaten varsa hangi bölgede olduğunu kontrol eder ve istenen bölgeyle
uyuşmuyorsa uyarır. Bu kontrol test sırasında eklendi: AWS aynı isimli kendi bucket'ın için hata
yerine "zaten senin" cevabı dönüyor. Kontrol olmasaydı dosyalar farklı bölgedeki bucket'a
gidebilir, bu da hem gecikme hem bölgeler arası veri transferi ücreti demekti.

### CPU izleyicide 5 dakikalık periyot
CloudWatch'un ücretsiz temel izlemesi EC2 metriklerini 5 dakikada bir üretir. Daha kısa periyotla
sorgu atmak yeni veri getirmez, sadece boş cevap döndürür. Bu yüzden izleyici son 5 dakikanın
ortalamasına bakar.

### "Saatte en fazla bir yedek" kuralı
CPU uzun süre yüksek kaldığında izleyici her turda eşiği aşıldı görür. Bu kural olmasaydı her
birkaç dakikada bir yeni yedek alınır ve yeni bir e-posta gönderilirdi.

### SNS ile bildirim
Script e-postayı doğrudan göndermiyor, bir SNS konusuna yayınlıyor. Abonelikler (e-posta, SMS,
Lambda) script'e dokunmadan eklenip çıkarılabiliyor. SMTP ile doğrudan gönderim olsaydı
sunucu ve şifre bilgisi koda girerdi ve her yeni alıcı bir kod değişikliği olurdu.

### En az yetki (IAM)
Scriptler yönetici kullanıcıyla değil, sadece gereken izinlere sahip ayrı bir kimlikle
çalışabilir. Politika tag koşulludur: sunucular yalnızca `Env=dev` ise durdurulabilir, yedekler
yalnızca `Olusturan=otomasyon` ise silinebilir, bucket'lar yalnızca `sena-otomasyon-*` adıyla
kullanılabilir. Test edildi: `Env=prod` tag'li sunucuda `UnauthorizedOperation`, başka bir
bucket adında `AccessDenied` alındı. Yönetici kimliğiyle çalışan hatalı bir script hesaptaki
her şeye zarar verebilirdi.

## Çalıştırma

```powershell
python -m venv .venv
.venv\Scripts\Activate.ps1
pip install -r requirements.txt
aws login

python kimim.py
python ec2_control.py --action list --env dev
python ec2_control.py --action stop --env dev --dry-run
python snapshots.py al --env dev
python snapshots.py temizle --gun 7            # sadece listeler
python snapshots.py temizle --gun 7 --sil      # siler
python s3_tools.py yukle <bucket> <dosya>

$env:SNS_TOPIC_ARN = "<topic-arn>"
python cpu_watcher.py --tag Role=yolo --aralik 60
```

Bütün scriptler `--region` (varsayılan `us-east-1`), `--profile` ve `-v` (ayrıntılı log) kabul eder.

## Maliyet

Bir saatlik test toplamda yaklaşık 0,05 $: `t3.micro` sunucu, public IPv4 adresi, yük testi
sırasındaki t3 kredi aşımı ve kısa ömürlü bir EBS yedeği. SNS e-postasının ilk 1000 bildirimi
ücretsiz. Test kaynakları iş bitince silindi.

## Sınırlar

- `cpu_watcher.py` yerel makine açıkken çalışır. Sürekli çalışması gereken bir ortamda aynı kod
  Lambda'ya taşınıp EventBridge ile zamanlanır ve IAM rolüyle yetkilendirilir.
- Sadece "eşik aşılınca e-posta" isteniyorsa CloudWatch Alarm + SNS kodsuz bir çözümdür. Python
  burada yedek alma ve tekrar önleme gibi ek mantık gerektiği için tercih edildi.
- Bellek (RAM) metriği EC2'de varsayılan olarak yoktur; CloudWatch Agent gerektirir.
