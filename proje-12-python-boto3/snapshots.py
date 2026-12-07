"""
snapshots.py — EBS disk yedekleri (snapshot) alır, listeler, eskileri temizler.

  python snapshots.py al --env dev                 # Env=dev sunucuların bütün disklerinin yedeği
  python snapshots.py al --volume-id vol-0abc...   # tek disk
  python snapshots.py listele
  python snapshots.py temizle --gun 30             # SADECE listeler (güvenli varsayılan)
  python snapshots.py temizle --gun 30 --sil       # gerçekten siler

Rehberde '--dry-run' bayrağı vardı; biz TERSİNE çevirdik: varsayılan 'sadece göster',
silmek için '--sil' yazmak gerekir. Bayrağı unutursan hiçbir şey silinmez.
"""
import argparse
import logging
from datetime import datetime, timedelta, timezone

from botocore.exceptions import ClientError

from ec2_control import sunuculari_bul
from ortak import calistir, log_ayarla, oturum, ortak_parser, tag_sozlugu

log = logging.getLogger("snapshots")

# Bu tag'i SADECE bizim scriptlerimiz koyar. Temizlik yalnızca bu tag'li yedekleri siler;
# elle aldığın önemli bir yedek "eski" diye asla silinmez.
OLUSTURAN = {"Key": "Olusturan", "Value": "otomasyon"}


def snapshot_al(ec2, volume_id, aciklama, ek_tagler=None):
    """Bir diskin yedeğini alır, tag'leri OLUŞTURURKEN koyar (sonradan değil: arada kalan tag'siz yedek olmasın)."""
    tagler = [OLUSTURAN, {"Key": "Name", "Value": f"oto-{volume_id}"}] + (ek_tagler or [])
    cevap = ec2.create_snapshot(
        VolumeId=volume_id,
        Description=aciklama,
        TagSpecifications=[{"ResourceType": "snapshot", "Tags": tagler}],
    )
    return cevap["SnapshotId"]


def sunucu_diskleri(sunucu):
    """describe_instances çıktısındaki BlockDeviceMappings'ten EBS disk ID'lerini çıkarır."""
    return [m["Ebs"]["VolumeId"] for m in sunucu.get("BlockDeviceMappings", []) if "Ebs" in m]


def otomasyon_snapshotlari(ec2, ek_filtreler=None):
    """Bizim aldığımız yedekleri tek tek döndürür (generator).

    OwnerIds=['self'] ŞART: yoksa AWS'deki herkesin public yedeklerini (on binlerce) tarar.
    """
    filtreler = [{"Name": "tag:Olusturan", "Values": [OLUSTURAN["Value"]]}] + (ek_filtreler or [])
    for sayfa in ec2.get_paginator("describe_snapshots").paginate(OwnerIds=["self"], Filters=filtreler):
        yield from sayfa["Snapshots"]


def yazdir(s):
    print(f"{s['SnapshotId']}  {s['State']:<9} {s['VolumeSize']:>3} GB  "
          f"{s['StartTime']:%Y-%m-%d %H:%M} UTC  {s['VolumeId']}  {s.get('Description', '')}")


def al(ec2, args):
    if args.volume_id:
        diskler = [(args.volume_id, "elle-secilen")]
    else:
        sunucular = sunuculari_bul(ec2, args.env, ["running", "stopped"])
        diskler = [(v, s["InstanceId"]) for s in sunucular for v in sunucu_diskleri(s)]
    if not diskler:
        log.info("Yedeklenecek disk bulunamadı.")
        return 0
    for volume_id, kaynak in diskler:
        snap = snapshot_al(ec2, volume_id, f"Otomatik yedek - {kaynak}",
                           [{"Key": "Kaynak", "Value": kaynak}])
        log.info("Yedek başladı: %s -> %s (birkaç dakikada 'completed' olur)", volume_id, snap)


def listele(ec2, args):
    adet = 0
    for s in otomasyon_snapshotlari(ec2):
        yazdir(s)
        adet += 1
    log.info("%d otomasyon yedeği var.", adet)


def temizle(ec2, args):
    # AWS saatleri UTC ve saat dilimli (aware) gelir. Karşılaştırdığımız tarih de öyle olmalı;
    # datetime.now() (saat dilimsiz) kullansaydık: "can't compare offset-naive and offset-aware".
    sinir = datetime.now(timezone.utc) - timedelta(days=args.gun)
    eskiler = [s for s in otomasyon_snapshotlari(ec2) if s["StartTime"] < sinir]
    if not eskiler:
        log.info("%d günden eski otomasyon yedeği yok.", args.gun)
        return 0
    for s in eskiler:
        yazdir(s)
    if not args.sil:
        log.info("[DRY-RUN] %d yedek silinecekti. Gerçekten silmek için --sil ekle.", len(eskiler))
        return 0
    silinen = 0
    for s in eskiler:
        try:
            ec2.delete_snapshot(SnapshotId=s["SnapshotId"])
            silinen += 1
            log.info("Silindi: %s", s["SnapshotId"])
        except ClientError as e:
            # Bir AMI'nin kullandığı yedek silinemez (InvalidSnapshot.InUse). Biri hata verdi diye
            # diğerlerini yarım bırakmıyoruz; uyarıp devam ediyoruz.
            log.warning("Silinemedi %s: %s", s["SnapshotId"], e.response["Error"]["Code"])
    log.info("%d/%d yedek silindi.", silinen, len(eskiler))


def main():
    ortak = ortak_parser()
    parser = argparse.ArgumentParser(description="EBS snapshot araçları")
    alt = parser.add_subparsers(dest="komut", required=True)

    p = alt.add_parser("al", parents=[ortak], help="Yedek al")
    hedef = p.add_mutually_exclusive_group(required=True)
    hedef.add_argument("--env", help="Bu Env tag'ine sahip sunucuların bütün diskleri")
    hedef.add_argument("--volume-id", help="Tek bir disk")
    p.set_defaults(fonk=al)

    p = alt.add_parser("listele", parents=[ortak], help="Otomasyon yedeklerini listele")
    p.set_defaults(fonk=listele)

    p = alt.add_parser("temizle", parents=[ortak], help="Eski otomasyon yedeklerini sil")
    p.add_argument("--gun", type=int, default=30, help="Bundan eski olanlar (varsayılan 30)")
    p.add_argument("--sil", action="store_true", help="Gerçekten sil (yoksa sadece listeler)")
    p.set_defaults(fonk=temizle)

    args = parser.parse_args()
    log_ayarla(args.verbose)
    if getattr(args, "gun", 0) < 0:
        parser.error("--gun negatif olamaz")
    ec2 = oturum(args).client("ec2")
    return args.fonk(ec2, args)


if __name__ == "__main__":
    calistir(main)
