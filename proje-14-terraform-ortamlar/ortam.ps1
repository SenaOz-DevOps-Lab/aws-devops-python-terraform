# ortam.ps1 — Doğru state + doğru değişken dosyasını BİRLİKTE seçer.
#
#   .\ortam.ps1 dev plan
#   .\ortam.ps1 dev apply
#   .\ortam.ps1 test destroy
#   .\ortam.ps1 prod plan
#   .\ortam.ps1 dev output
#
# Neden bu script? En tehlikeli hata: dev state'i açıkken test.tfvars ile apply yapmak.
# Terraform o zaman dev'deki her şeyin adını "test" yapmaya, yani SİLİP YENİDEN KURMAYA çalışır.
# Script iki dosyayı hep aynı ortam adından seçtiği için bu karışıklık olamaz.
param(
    [Parameter(Mandatory)][ValidateSet("dev", "test", "prod")][string]$Ortam,
    [ValidateSet("plan", "apply", "destroy", "output")][string]$Islem = "plan"
)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

Write-Host "=== Ortam: $Ortam | İşlem: $Islem ===" -ForegroundColor Cyan
terraform init -reconfigure -input=false "-backend-config=envs/$Ortam.s3.tfbackend" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "terraform init başarısız" }

if ($Islem -eq "output") { terraform output; exit $LASTEXITCODE }
terraform $Islem "-var-file=envs/$Ortam.tfvars"
exit $LASTEXITCODE
