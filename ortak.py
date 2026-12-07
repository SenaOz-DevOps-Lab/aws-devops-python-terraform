"""
ortak.py — Bütün scriptlerin paylaştığı parçalar.

Neden ayrı bir dosya?
  Her script aynı şeyleri yapıyor: bölge/profil argümanı almak, AWS oturumu açmak,
  loglamayı ayarlamak, AWS hatalarını okunur yazmak. Bunları 5 dosyaya kopyalasaydık
  birinde düzelttiğimiz hatayı diğerlerinde unuturduk (Terraform'daki "modül" fikrinin aynısı).
"""
import argparse
import logging
import sys

import boto3
from botocore.exceptions import BotoCoreError, ClientError

# Bölgeyi HER ZAMAN açıkça veriyoruz. En sık hata: sunucu us-east-1'de, script başka bölgeye bakıyor
# ve hata vermeden "sunucu yok" diyor.
VARSAYILAN_BOLGE = "us-east-1"


def ortak_parser():
    """Her scriptin (ve alt komutun) kabul ettiği ortak argümanlar.

    add_help=False: bu parser tek başına kullanılmaz, başka parser'lara 'parents' olarak eklenir.
    """
    p = argparse.ArgumentParser(add_help=False)
    p.add_argument("--region", default=VARSAYILAN_BOLGE,
                   help=f"AWS bölgesi (varsayılan: {VARSAYILAN_BOLGE})")
    p.add_argument("--profile", default=None,
                   help="~/.aws/config içindeki profil adı (ör. otomasyon). Verilmezse 'default'.")
    p.add_argument("-v", "--verbose", action="store_true", help="Ayrıntılı (DEBUG) log")
    return p


def oturum(args):
    """boto3 oturumu. Anahtar KODDA YOK: boto3 onu profilden / aws login oturumundan / IAM rolünden bulur."""
    return boto3.Session(profile_name=args.profile, region_name=args.region)


def log_ayarla(verbose=False):
    """print yerine logging: her satırda saat ve seviye olur, cron'da dosyaya yönlendirmek kolaylaşır."""
    logging.basicConfig(
        level=logging.DEBUG if verbose else logging.INFO,
        format="%(asctime)s %(levelname)-7s %(message)s",
        datefmt="%H:%M:%S",
    )
    # boto3'ün kendi iç logları çok gürültülü; sadece uyarı ve üstünü göster
    for gurultulu in ("botocore", "boto3", "urllib3"):
        logging.getLogger(gurultulu).setLevel(logging.WARNING)


def tag_sozlugu(tags):
    """AWS tag'leri [{"Key": "Env", "Value": "dev"}, ...] gelir; {"Env": "dev"} sözlüğüne çevirir.

    'tags or []': tag'i hiç olmayan kaynakta AWS 'Tags' alanını hiç göndermez, None gelir.
    """
    return {t["Key"]: t["Value"] for t in tags or []}


def calistir(main):
    """main() fonksiyonunu çalıştırır; AWS hatalarını 40 satırlık Python dökümü yerine tek satır yazar."""
    try:
        sys.exit(main() or 0)
    except ClientError as e:
        # AWS'nin "hayır" cevabı: yetki yok, kaynak yok, ad dolu...
        hata = e.response["Error"]
        logging.error("AWS hatası: %s — %s", hata["Code"], hata["Message"])
        if hata["Code"] in ("UnauthorizedOperation", "AccessDenied", "AccessDeniedException"):
            logging.error("İpucu: Bu kullanıcının/profilin bu işe IAM izni yok.")
        sys.exit(1)
    except BotoCoreError as e:
        # AWS'ye hiç ulaşamadık: kimlik yok, oturum dolmuş, internet yok...
        logging.error("Bağlantı/kimlik hatası: %s", e)
        logging.error("İpucu: 'aws login' ile oturumu yenile ya da --profile değerini kontrol et.")
        sys.exit(1)
    except KeyboardInterrupt:
        logging.info("Ctrl+C ile durduruldu.")
        sys.exit(130)
