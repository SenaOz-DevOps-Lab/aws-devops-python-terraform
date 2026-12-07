"""
ec2_control.py — Env tag'ine göre EC2 sunucularını listeler, durdurur, başlatır.

  python ec2_control.py --action list  --env dev
  python ec2_control.py --action stop  --env dev --dry-run     # yetkiyi dener, işlem YAPMAZ
  python ec2_control.py --action stop  --env dev
  python ec2_control.py --action start --env dev

Bilinçli olarak 'terminate' YOK: geri dönüşü olmayan işlem otomasyon scriptine konmaz;
bir yazım hatası veri kaybına dönüşür.
"""
import argparse
import logging

from botocore.exceptions import ClientError

from ortak import calistir, log_ayarla, oturum, ortak_parser, tag_sozlugu

log = logging.getLogger("ec2_control")

# Her işlem SADECE uygun durumdaki sunuculara uygulanır:
# stop -> çalışanlar, start -> duranlar. Script iki kez çalışsa da ikinci sefer
# "yapacak iş yok" der, hata vermez. Buna idempotent denir.
HEDEF_DURUMLAR = {
    "list": ["pending", "running", "stopping", "stopped"],
    "stop": ["running"],
    "start": ["stopped"],
}


def sunuculari_bul(ec2, env, durumlar):
    """Env tag'i eşleşen ve istenen durumdaki sunucuları döndürür.

    Tag filtresi olmasa describe_instances hesaptaki BÜTÜN sunucuları döner
    ve 'stop' hepsini kapatırdı.
    """
    filtreler = [
        {"Name": "tag:Env", "Values": [env]},
        {"Name": "instance-state-name", "Values": durumlar},
    ]
    sunucular = []
    # Paginator: AWS uzun listeleri sayfalara böler. 5 sunucuda fark etmez,
    # 500 sunucuda paginator'sız kod bazılarını sessizce atlar.
    for sayfa in ec2.get_paginator("describe_instances").paginate(Filters=filtreler):
        for rezervasyon in sayfa["Reservations"]:
            sunucular.extend(rezervasyon["Instances"])
    return sunucular


def yazdir(sunucular):
    for s in sunucular:
        etiket = tag_sozlugu(s.get("Tags"))
        print(f"{s['InstanceId']}  {s['State']['Name']:<9} {s['InstanceType']:<10} "
              f"{s.get('PublicIpAddress', '-'):<15} {etiket.get('Name', '-')}")


def yetki_kontrol(islem, ids):
    """DryRun=True: AWS işi YAPMAZ, sadece 'yetkin var mı?' sorusunu cevaplar.

    Yetki varsa AWS garip bir şekilde 'DryRunOperation' HATASI fırlatır; bu iyi haberdir.
    Yetki yoksa 'UnauthorizedOperation' gelir; onu yukarı fırlatıyoruz, ortak.calistir okunur yazar.
    """
    try:
        islem(InstanceIds=ids, DryRun=True)
    except ClientError as e:
        if e.response["Error"]["Code"] != "DryRunOperation":
            raise


def main():
    parser = argparse.ArgumentParser(description="Tag'e göre EC2 yönetimi", parents=[ortak_parser()])
    parser.add_argument("--action", required=True, choices=["list", "start", "stop"])
    parser.add_argument("--env", required=True, help="Env tag değeri (ör. dev)")
    parser.add_argument("--dry-run", action="store_true", help="Sadece göster ve yetkiyi dene")
    args = parser.parse_args()
    log_ayarla(args.verbose)

    ec2 = oturum(args).client("ec2")
    sunucular = sunuculari_bul(ec2, args.env, HEDEF_DURUMLAR[args.action])

    if not sunucular:
        if args.action == "list":
            log.info("Env=%s etiketli sunucu yok (bölge: %s).", args.env, args.region)
        else:
            log.info("'%s' uygulanacak sunucu yok — hepsi zaten %s.", args.action,
                     "durmuş" if args.action == "stop" else "çalışıyor")
        return 0

    yazdir(sunucular)
    if args.action == "list":
        return 0

    ids = [s["InstanceId"] for s in sunucular]
    islem = ec2.stop_instances if args.action == "stop" else ec2.start_instances
    yetki_kontrol(islem, ids)

    if args.dry_run:
        log.info("[DRY-RUN] Yetki var. %d sunucuya '%s' uygulanacaktı: %s",
                 len(ids), args.action, ", ".join(ids))
        return 0

    islem(InstanceIds=ids)
    # stop/start komutu anında döner ama sunucu birkaç saniye-dakika 'stopping/pending' kalır.
    # Waiter, AWS'ye 15 sn'de bir sorarak gerçekten durana/açılana kadar bekler.
    # Olmasaydı script "bitti" derdi; arkasından gelen adım (ör. snapshot) yarım işe denk gelirdi.
    beklenen = "instance_stopped" if args.action == "stop" else "instance_running"
    log.info("'%s' gönderildi, sunucuların hazır olması bekleniyor...", args.action)
    ec2.get_waiter(beklenen).wait(InstanceIds=ids)
    log.info("Tamam: %d sunucu %s.", len(ids), "durdu" if args.action == "stop" else "çalışıyor")
    return 0


if __name__ == "__main__":
    calistir(main)
