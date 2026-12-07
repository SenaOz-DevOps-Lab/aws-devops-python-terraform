# Proje 14 — Çoklu Ortam (dev / test / prod) + GitHub Actions

Proje 13'ün kodu **modüllere** bölündü; aynı modüller sadece değişken değiştirilerek üç ortam kurar.
Her ortamın **ayrı state dosyası** var. Değişiklikler PR'da otomatik **plan**lanır, `main`'e
girince **onayla** uygulanır. GitHub AWS'ye **anahtarsız (OIDC)** girer.

```
main.tf ─► module "ag"          VPC, subnet'ler            (modules/ag)
        ─► module "web"         SG + EC2 + ALB             (modules/web)
        ─► module "veritabani"  RDS — sadece prod'da (count) (modules/veritabani)

envs/dev.tfvars   + envs/dev.s3.tfbackend   -> S3: proje-14/dev/terraform.tfstate
envs/test.tfvars  + envs/test.s3.tfbackend  -> S3: proje-14/test/terraform.tfstate
envs/prod.tfvars  + envs/prod.s3.tfbackend  -> S3: proje-14/prod/terraform.tfstate
```

| | dev | test | prod |
|---|---|---|---|
| VPC | 10.1.0.0/16 | 10.2.0.0/16 | 10.3.0.0/16 |
| Web sunucusu | 1 × t3.micro | 2 × t3.micro | 2 × t3.small |
| Veritabanı | yok | yok | RDS, Multi-AZ, 7 gün yedek |
| Kaynak sayısı | 23 | 25 | 29 (sadece plan) |

**Neden ayrı state (workspace değil)?** Workspace'te hangi ortamda olduğun komutta görünmez;
"dev sandım, prod'u sildim" hatası en çok orada olur. Burada ortam her komutta açıkça yazılı
(`.\ortam.ps1 dev ...`) ve `ortam.ps1` state ile değişken dosyasını hep BİRLİKTE seçer.

**Neden OIDC?** Secret'ta süresiz bir AWS anahtarı yerine, her çalışmada ~1 saatlik geçici kimlik.
Rol sadece BU reponun PR'larına, `main` dalına ve `dev` environment'ına güvenir (`github-oidc/`).

---

## Komutlar (≈ 60 dk)

> Önce Proje 13'ün **Part 3'ü (bootstrap)** yapılmış olmalı: state bucket'ı orada kuruluyor.
> `aws login` · `cd D:\D_SenaOz\DEVOPS\16.Proje_AWS_Python_Terraform\proje-14-terraform-ortamlar`

### Part 1 — dev ortamı (≈ 8 dk)
```powershell
.\ortam.ps1 dev plan
```
👀 `=== Ortam: dev ===` ve `Plan: 23 to add`. Kaynak adlarında `sena-lab-dev-...`, plan'da
`module.ag.aws_vpc.ana`, `module.web.aws_lb.web` gibi **modül adresleri**. 📸
```powershell
.\ortam.ps1 dev apply        # yes
```
👀 `site_adresi`. 2-3 dk sonra tarayıcıda aç → başlık **"sena-lab · DEV"**. 📸

### Part 2 — test ortamı, dev'in yanında (≈ 8 dk)
```powershell
.\ortam.ps1 test plan
```
👀 `Plan: 25 to add` (2 sunucu). Dev'e hiç dokunmuyor: ayrı state. 📸
```powershell
.\ortam.ps1 test apply       # yes
.\ortam.ps1 dev output
.\ortam.ps1 test output
```
👀 İki farklı site adresi; test sayfası **"sena-lab · TEST"** ve yenileyince AZ değişiyor (2 sunucu). 📸
```powershell
aws s3 ls s3://sena-lab-tfstate-20261207/proje-14/ --recursive
aws ec2 describe-vpcs --filters Name=tag:Proje,Values=sena-lab --query "Vpcs[].[CidrBlock,Tags[?Key=='Ortam']|[0].Value]" --output table
```
👀 `proje-14/dev/...` ve `proje-14/test/...` ayrı state dosyaları; VPC'ler `10.1` dev, `10.2` test
(`Ortam` tag'i `default_tags`'ten geldi). 📸

### Part 3 — prod: sadece plan (≈ 2 dk)
```powershell
.\ortam.ps1 prod plan
```
👀 `Plan: 29 to add`: `t3.small`, `module.veritabani[0]...`, `multi_az = true`,
`backup_retention_period = 7`. Aynı kod, farklı değişkenler → farklı altyapı. **Apply YOK.** 📸

### Part 4 — test'i kapat, dev ayakta kalsın (≈ 3 dk)
```powershell
.\ortam.ps1 test destroy     # yes
```
👀 `25 destroyed`; dev sitesi hâlâ açılıyor (ortamlar birbirinden bağımsız). 📸

### Part 5 — GitHub Actions + OIDC (≈ 20 dk)

**5a. Repo adı** GitHub'da tam olarak `aws-devops-python-terraform` olmalı (sonunda tire OLMAMALI),
çünkü OIDC rolü bu ada güveniyor. Settings → Repository name → Rename. Sonra:
```powershell
cd ..
git remote set-url origin https://github.com/SenaOz-DevOps-Lab/aws-devops-python-terraform.git
cd proje-14-terraform-ortamlar
```

**5b. AWS'de OIDC rolü:**
```powershell
cd github-oidc
terraform init
terraform apply              # yes -> 4 added
terraform output -raw rol_arn
cd ..
```
👀 `arn:aws:iam::...:role/github-actions-terraform`. 📸

**5c. GitHub ayarları (tarayıcıda):**
1. Repo → **Settings → Secrets and variables → Actions → New repository secret**
   Name: `AWS_ROLE_ARN`, Secret: yukarıdaki ARN.
2. Repo → **Settings → Environments → New environment** → `dev` →
   **Required reviewers**: kendini ekle → **Save protection rules**. 📸

**5d. Branch + PR:**
```powershell
cd ..
git checkout -b terraform-proje-14
git add .
git status
```
👀 Listede `.terraform/`, `*.tfstate` YOK; `envs/*.tfvars` VAR (şifre içermiyor). Doğruysa:
```powershell
git commit -m "Proje 13 RDS + remote state, Proje 14 modüller, ortamlar ve CI"
git push -u origin terraform-proje-14
```
PR'ı aç: https://github.com/SenaOz-DevOps-Lab/aws-devops-python-terraform/compare/main...terraform-proje-14
→ **Create pull request** (base: `main` — upstream değil, kendi repon).

👀 PR'da **terraform-proje-14 / plan** check'i çalışıyor → yeşil. Actions → o çalışma → **Summary**:
plan çıktısı **"No changes"** — çünkü dev'i Part 1'de sen kurdun ve GitHub AYNI state'i S3'ten okudu. 📸

**5e. Merge → onaylı apply:**
PR'ı **Merge** et. Actions'ta yeni çalışma: `plan` → `apply` **"Waiting for review"**. 📸
**Review deployments → dev → Approve and deploy.** 👀 `apply` yeşil, `No changes`, Summary'de site adresi. 📸

### Part 6 — Temizlik (CI ile)
GitHub → **Actions → terraform-proje-14 → Run workflow** → `islem: destroy` → Run → onayla.
👀 `destroy` işi `23 destroyed`. 📸 Yerelde doğrula:
```powershell
.\ortam.ps1 dev plan
```
👀 `Plan: 23 to add` = hiçbir şey kalmamış.

OIDC rolü ve state bucket'ı ücretsiz/kuruşluk, kalabilir. Tamamen kaldırmak istersen:
`cd github-oidc; terraform destroy`.
