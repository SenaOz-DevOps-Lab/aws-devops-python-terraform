"""
cpu_watcher.py — Tag'li sunucuların CPU'sunu izler; eşik aşılırsa disk yedeği alır ve SNS ile haber verir.

  python cpu_watcher.py --tag Role=yolo --topic-arn arn:aws:sns:us-east-1:HESAP:otomasyon-uyarilar
  python cpu_watcher.py --tag Role=yolo --esik 50 --aralik 60      # test: düşük eşik, sık kontrol
  python cpu_watcher.py --tag Role=yolo --tek-sefer                # tek tur (cron / Görev Zamanlayıcı)

Topic ARN'i her seferinde yazmamak için: $env:SNS_TOPIC_ARN = "arn:aws:sns:..."

Dürüst not: "CPU yüksekse mail at" kısmını CloudWatch Alarm + SNS KODSUZ ve 7/24 yapar.
Python'ı EK MANTIK için seçtik: yedek al + "son 1 saatte alındıysa tekrar alma" kuralı.
Gerçek hayatta bu kod Lambda'da çalışır, EventBridge 5 dakikada bir tetikler.
"""
import argparse
import logging
import os
import time
from datetime import datetime, timedelta, timezone

from ortak import calistir, log_ayarla, oturum, ortak_parser, tag_sozlugu
from snapshots import otomasyon_snapshotlari, snapshot_al, sunucu_diskleri

log = logging.getLogger("cpu_watcher")

# Bu tag sayesinde "bu yedek CPU alarmı yüzünden alındı" diye ayırt edebiliyoruz.
# Olusturan=otomasyon da konduğu için snapshots.py temizle bunları da temizler.
SEBEP = {"Key": "Sebep", "Value": "cpu-yuksek"}


def tag_ayir(metin):
    """'Role=yolo' -> ('Role', 'yolo')"""
    if "=" not in metin:
        raise argparse.ArgumentTypeError("KEY=VALUE biçiminde olmalı, ör. Role=yolo")
    anahtar, deger = metin.split("=", 1)
    return anahtar, deger


def calisan_sunucular(ec2, anahtar, deger):
    filtreler = [
        {"Name": f"tag:{anahtar}", "Values": [deger]},
        {"Name": "instance-state-name", "Values": ["running"]},
    ]
    sunucular = []
    for sayfa in ec2.get_paginator("describe_instances").paginate(Filters=filtreler):
        for rezervasyon in sayfa["Reservations"]:
            sunucular.extend(rezervasyon["Instances"])
    return sunucular


def cpu_son(cw, instance_id, dakika):
    """Son 'dakika' içindeki EN GÜNCEL 5 dakikalık CPU ortalamasını döndürür; veri yoksa None.

    - Period=300: ücretsiz (basic) izlemede EC2 5 dakikada bir veri gönderir.
      Period=60 deseydik boş liste gelirdi (1 dakikalık veri 'detailed monitoring', ücretli).
    - Datapoints SIRASIZ gelir -> zamana göre sıralayıp sonuncuyu alıyoruz.
    - Yeni açılan sunucuda liste BOŞ olabilir -> None.
    """
    simdi = datetime.now(timezone.utc)
    cevap = cw.get_metric_statistics(
        Namespace="AWS/EC2",
        MetricName="CPUUtilization",
        Dimensions=[{"Name": "InstanceId", "Value": instance_id}],
        StartTime=simdi - timedelta(minutes=dakika),
        EndTime=simdi,
        Period=300,
        Statistics=["Average"],
    )
    noktalar = sorted(cevap["Datapoints"], key=lambda n: n["Timestamp"])
    return noktalar[-1]["Average"] if noktalar else None


def yakinda_yedek_var_mi(ec2, volume_id, saat):
    """Bu disk için son 'saat' içinde CPU yüzünden yedek alındıysa onun ID'sini döndürür.

    İDEMPOTENCY: Bu kontrol olmasaydı CPU 3 saat yüksek kaldığında 5 dakikada bir
    = 36 yedek + 36 mail. Fatura ve mail kutusu dolardı.
    """
    sinir = datetime.now(timezone.utc) - timedelta(hours=saat)
    filtre = [{"Name": "volume-id", "Values": [volume_id]},
              {"Name": f"tag:{SEBEP['Key']}", "Values": [SEBEP["Value"]]}]
    for s in otomasyon_snapshotlari(ec2, filtre):
        if s["StartTime"] > sinir:
            return s["SnapshotId"]
    return None


def bildir(sns, topic_arn, konu, mesaj):
    if not topic_arn:
        log.warning("SNS topic verilmedi, bildirim atlandı. Mesaj:\n%s", mesaj)
        return
    # SNS e-posta konusu en fazla 100 karakter olabilir
    sns.publish(TopicArn=topic_arn, Subject=konu[:100], Message=mesaj)
    log.info("Bildirim gönderildi (mail gelmezse: abonelik onaylandı mı? spam klasörü?).")


def tur(ec2, cw, sns, args):
    """Bir kontrol turu: sunucuları bul -> CPU'ya bak -> gerekirse yedek + bildirim."""
    anahtar, deger = args.tag
    sunucular = calisan_sunucular(ec2, anahtar, deger)
    if not sunucular:
        log.info("%s=%s etiketli çalışan sunucu yok.", anahtar, deger)
        return

    for s in sunucular:
        iid = s["InstanceId"]
        ad = tag_sozlugu(s.get("Tags")).get("Name", iid)
        cpu = cpu_son(cw, iid, args.dakika)

        if cpu is None:
            log.info("%s (%s): henüz CPU verisi yok (yeni açıldıysa 5-10 dk bekle).", ad, iid)
            continue
        if cpu <= args.esik:
            log.info("%s: CPU %%%.1f (eşik %%%.0f) — normal.", ad, cpu, args.esik)
            continue

        log.warning("%s: CPU %%%.1f > eşik %%%.0f!", ad, cpu, args.esik)
        alinanlar = []
        for volume_id in sunucu_diskleri(s):
            onceki = yakinda_yedek_var_mi(ec2, volume_id, args.bekleme)
            if onceki:
                log.info("  %s: son %d saatte zaten yedek var (%s), atlanıyor.",
                         volume_id, args.bekleme, onceki)
                continue
            snap = snapshot_al(ec2, volume_id, f"CPU %{cpu:.0f} - {iid}",
                               [SEBEP, {"Key": "Kaynak", "Value": iid}])
            log.info("  Yedek alındı: %s -> %s", volume_id, snap)
            alinanlar.append(f"{volume_id} -> {snap}")

        # Sadece YENİ yedek alındıysa haber ver: aynı olay için tekrar tekrar mail atmıyoruz
        if alinanlar:
            mesaj = (f"{ad} ({iid}) sunucusunun CPU kullanımı %{cpu:.1f} "
                     f"(eşik %{args.esik:.0f}).\n\nAlınan yedekler:\n" + "\n".join(alinanlar))
            bildir(sns, args.topic_arn, f"CPU yüksek: {ad}", mesaj)


def main():
    parser = argparse.ArgumentParser(description="CPU izleyici + otomatik yedek + bildirim",
                                     parents=[ortak_parser()])
    parser.add_argument("--tag", type=tag_ayir, default=("Role", "yolo"),
                        help="İzlenecek sunucuların tag'i, KEY=VALUE (varsayılan Role=yolo)")
    parser.add_argument("--esik", type=float, default=80.0, help="CPU eşiği, yüzde (varsayılan 80)")
    parser.add_argument("--dakika", type=int, default=15, help="Kaç dakikalık geçmişe bakılsın (varsayılan 15)")
    parser.add_argument("--aralik", type=int, default=300, help="Turlar arası saniye (varsayılan 300)")
    parser.add_argument("--bekleme", type=int, default=1, help="Aynı disk için yedekler arası en az saat (varsayılan 1)")
    parser.add_argument("--topic-arn", default=os.environ.get("SNS_TOPIC_ARN"),
                        help="SNS topic ARN (ya da SNS_TOPIC_ARN ortam değişkeni)")
    parser.add_argument("--tek-sefer", action="store_true", help="Bir tur çalış ve çık")
    args = parser.parse_args()
    log_ayarla(args.verbose)

    s = oturum(args)
    ec2, cw, sns = s.client("ec2"), s.client("cloudwatch"), s.client("sns")

    log.info("İzleniyor: %s=%s, eşik %%%.0f, her %d sn. Çıkmak için Ctrl+C.",
             args.tag[0], args.tag[1], args.esik, args.aralik)
    while True:
        tur(ec2, cw, sns, args)
        if args.tek_sefer:
            return 0
        time.sleep(args.aralik)


if __name__ == "__main__":
    calistir(main)
