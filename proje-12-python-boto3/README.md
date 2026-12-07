# AWS Otomasyon Araçları (Python + boto3)

Çalışan AWS kaynakları üzerinde günlük işleri yapan küçük komut satırı araçları:
sunucuları tag'e göre durdurma/başlatma, S3 işlemleri, disk yedekleri ve
**CPU yükselince otomatik yedek + e-posta bildirimi**.

## Dosyalar

| Dosya | Ne yapar |
|---|---|
| `ortak.py` | Ortak parçalar: bölge/profil argümanları, oturum, loglama, okunur AWS hataları |
| `kimim.py` | Hangi kimlikle, hangi bölgeye bağlıyım? Sunucuları listeler. |
| `ec2_control.py` | `Env` tag'ine göre `list` / `stop` / `start` (+ `--dry-run`, waiter) |
| `s3_tools.py` | `olustur` / `yukle` / `indir` / `listele` |
| `snapshots.py` | `al` / `listele` / `temizle` (varsayılan sadece gösterir, `--sil` ile siler) |
| `cpu_watcher.py` | CPU eşik aşınca → disk yedeği → SNS e-postası; aynı disk için saatte en fazla 1 yedek |
| `iam/otomasyon-policy.json` | Scriptler için **en az yetki** politikası |
| `test-sunucu-userdata.sh` | Test sunucusunda CPU'yu kendiliğinden %100'e çıkaran açılış scripti |

## Mimari

```
            ┌──────────────── senin bilgisayarın ────────────────┐
            │ ec2_control.py   s3_tools.py   snapshots.py        │
            │ cpu_watcher.py ── her 5 dk ──┐                      │
            └──────────────────────────────┼──────────────────────┘
                                           │ boto3 (HTTPS, AWS API)
     ┌──────────────┬──────────────────────┼───────────────┬──────────────┐
     ▼              ▼                      ▼               ▼              ▼
  EC2 (tag'li)   CloudWatch            EBS snapshot       S3            SNS ──► e-posta
  start/stop     CPU metriği okunur    yedek alınır/silinir  dosyalar   uyarı
```

## Kurulum

```powershell
python -m venv .venv
.venv\Scripts\Activate.ps1          # satır başında (.venv) görmelisin
pip install -r requirements.txt
aws login                           # kimlik: koda anahtar YAZILMAZ
python kimim.py
```

Ortak argümanlar her scriptte vardır: `--region` (varsayılan `us-east-1`), `--profile`, `-v`.

## Uygulama planı (≈ 1 saat)

> `ARN`, `HESAP`, `i-...`, `snap-...`, e-posta gibi yerleri kendi değerlerinle değiştir.

**0-10 dk — Kurulum:** yukarıdaki komutlar. `kimim.py` kimliğini ve `0 sunucu` göstermeli.

**10-15 dk — Test sunucusu + bildirim konusu**
```powershell
aws ec2 run-instances --region us-east-1 `
  --image-id resolve:ssm:/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id `
  --instance-type t3.micro `
  --user-data file://test-sunucu-userdata.sh `
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=test-1},{Key=Env,Value=dev},{Key=Role,Value=yolo}]" `
  --query "Instances[0].InstanceId" --output text

aws sns create-topic --name otomasyon-uyarilar --query TopicArn --output text
aws sns subscribe --topic-arn ARN --protocol email --notification-endpoint EPOSTAN
```
Gelen maildeki **Confirm subscription** linkine tıkla (spam klasörüne de bak). Onaylanmazsa mail gelmez.

**15-25 dk — ec2_control.py**
```powershell
python ec2_control.py --action list --env dev
python ec2_control.py --action stop --env dev --dry-run
python ec2_control.py --action stop --env dev
python ec2_control.py --action stop --env dev          # 2. kez: "zaten durmuş" (idempotent)
python ec2_control.py --action start --env dev         # yük testi sayacı burada sıfırlanır
python ec2_control.py --action list --env prod         # bilerek boz: boş, hata yok — neden?
```

**25-35 dk — s3_tools.py + snapshots.py**
```powershell
python s3_tools.py olustur sena-otomasyon-20261207
python s3_tools.py yukle   sena-otomasyon-20261207 README.md --anahtar raporlar/README.md
python s3_tools.py listele sena-otomasyon-20261207
python s3_tools.py olustur sena-otomasyon-20261207 --region eu-central-1   # bilerek boz

python snapshots.py al --env dev
python snapshots.py listele
python snapshots.py temizle --gun 0                    # sadece listeler, SİLMEZ
```

**35-55 dk — cpu_watcher.py** (sunucu `start`'tan ~12 dk sonra yük başlar)
```powershell
$env:SNS_TOPIC_ARN = "ARN"
python cpu_watcher.py --tag Role=yolo --aralik 60
```
Beklenen sıra: `CPU %0.5 — normal` → (yük başlayınca, 5-10 dk gecikmeyle) `CPU %99 > eşik` →
`Yedek alındı` → mail → sonraki turlarda `son 1 saatte zaten yedek var, atlanıyor`. Ctrl+C ile çık.

**55-60 dk — TEMİZLİK (atlama!)**
```powershell
python snapshots.py temizle --gun 0 --sil
aws ec2 terminate-instances --instance-ids i-... --region us-east-1
aws s3 rb s3://sena-otomasyon-20261207 --force
```
SNS konusu ücretsizdir, Proje 13-14 için kalabilir.

## Bonus (+15 dk): En az yetki — `AccessDenied` görmek

`sena-admin` her şeye yetkili; script hata yaparsa her şeyi bozabilir. Scriptler için sadece
gereken izinlere sahip ayrı bir kullanıcı:

```powershell
aws iam create-user --user-name otomasyon-script
aws iam put-user-policy --user-name otomasyon-script --policy-name otomasyon `
  --policy-document file://iam/otomasyon-policy.json
aws iam create-access-key --user-name otomasyon-script     # çıktıyı kimseyle paylaşma
aws configure --profile otomasyon                          # anahtarları buraya gir, bölge us-east-1
python kimim.py --profile otomasyon
```
Politika neye izin veriyor: sunucuları **sadece `Env=dev` ise** durdur/başlat, **sadece
`Olusturan=otomasyon` tag'li** yedekleri sil, **sadece `sena-otomasyon-*`** bucket'ları kullan.
Deneyler: `Env=prod` tag'li bir sunucuyu durdurmayı dene → `UnauthorizedOperation`;
`s3_tools.py olustur baska-bucket-123 --profile otomasyon` → `AccessDenied`.
İş bitince anahtarı sil: `aws iam delete-access-key --user-name otomasyon-script --access-key-id AKIA...`

## Güvenlik önlemleri (neden böyle yazıldı)

- **Kodda anahtar yok:** boto3 kimliği `aws login` / profil / IAM rolünden bulur.
- **Tag ile hedefleme:** script sadece `Env=dev` ya da `Role=yolo` etiketli kaynaklara dokunur.
- **Geri alınamaz işlem yok:** `terminate` bilerek eklenmedi; yedek silme varsayılan olarak kapalı (`--sil`).
- **`DryRun=True`** ile işlemden önce yetki denenir.
- **Idempotent:** iki kez çalışmak zarar vermez (zaten duran sunucu, zaten alınmış yedek atlanır).
- **Paginator:** listeler 1000 kayıttan uzun olsa bile eksiksiz işlenir.
- **En az yetki:** `iam/otomasyon-policy.json` tag koşullarıyla sınırlandırılmış.

## Maliyet notu

Test sunucusu `t3.micro` ≈ 0,01 $/saat + açık IPv4 ≈ 0,005 $/saat; yük testi sırasında
t3 "unlimited" kredi aşımı birkaç sent. 8 GB yedek ≈ 0,40 $/ay (testten sonra silinir).
1 saatlik çalışmanın toplamı ≈ **0,05 $**. SNS e-posta ilk 1000 bildirim ücretsiz.

## Sınırlar / gerçek hayatta

- `cpu_watcher.py` bilgisayar açıkken çalışır. Üretimde **Lambda + EventBridge** (5 dk'da bir) ve
  anahtar yerine **IAM rolü** kullanılır.
- Sadece eşik + mail isteniyorsa **CloudWatch Alarm + SNS** kodsuz ve 7/24 çözer;
  Python, yedek alma ve "saatte 1" kuralı gibi ek mantık gerektiğinde seçilir.
- RAM metriği varsayılan gelmez (CloudWatch Agent gerekir).

**CV:** Boto3 ile EC2 yaşam döngüsü yönetimi, otomatik snapshot alma/temizleme ve CloudWatch
metriklerine dayalı uyarı sistemi geliştirdim; SNS ile bildirim entegre ettim; scriptleri tag
koşullu en az yetki IAM politikasıyla sınırladım.
