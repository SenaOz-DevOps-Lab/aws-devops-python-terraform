"""
s3_tools.py — S3 bucket oluşturur, dosya yükler/indirir, içeriği listeler.

  python s3_tools.py olustur sena-otomasyon-20261207
  python s3_tools.py yukle   sena-otomasyon-20261207 README.md --anahtar raporlar/README.md
  python s3_tools.py listele sena-otomasyon-20261207
  python s3_tools.py indir   sena-otomasyon-20261207 raporlar/README.md indirilen.md

Bucket adı DÜNYADA benzersiz olmalı: sonuna tarih/sayı ekle. Ad 'sena-otomasyon-' ile
başlarsa iam/otomasyon-policy.json'daki kısıtlı kullanıcı da kullanabilir.
"""
import argparse
import logging
import os

from botocore.exceptions import ClientError

from ortak import calistir, log_ayarla, oturum, ortak_parser

log = logging.getLogger("s3_tools")


def olustur(s3, args):
    parametre = {"Bucket": args.bucket}
    # TUZAK: us-east-1'de LocationConstraint VERİLMEZ (verilirse hata),
    # diğer bütün bölgelerde ZORUNLU (verilmezse hata).
    if args.region != "us-east-1":
        parametre["CreateBucketConfiguration"] = {"LocationConstraint": args.region}
    try:
        s3.create_bucket(**parametre)
        # Yeni bucket'larda 'public erişim engeli' ve şifreleme (SSE-S3) AWS tarafından varsayılan açık.
        log.info("Bucket oluşturuldu: %s (%s)", args.bucket, args.region)
    except ClientError as e:
        if e.response["Error"]["Code"] == "BucketAlreadyOwnedByYou":
            # Ad zaten bizim. Ama hangi bölgede? Bucket adları DÜNYADA tek olduğu için aynı adı
            # başka bölgede açamazsın; AWS bunu hata değil "zaten senin" diye bildirir.
            # us-east-1 bucket'larında LocationConstraint None gelir.
            konum = s3.get_bucket_location(Bucket=args.bucket)["LocationConstraint"] or "us-east-1"
            if konum == args.region:
                log.info("Bucket zaten senin, bir şey yapmadım: %s", args.bucket)  # idempotent
            else:
                log.warning("Bu ad zaten SENİN bucket'ın ama %s bölgesinde (istenen: %s). "
                            "Bucket adları dünyada tek: aynı adla başka bölgede açılamaz.",
                            konum, args.region)
                return 1
        else:
            raise  # BucketAlreadyExists = bu ad dünyada başkasında


def yukle(s3, args):
    if not os.path.isfile(args.dosya):
        log.error("Dosya yok: %s", args.dosya)
        return 1
    anahtar = args.anahtar or os.path.basename(args.dosya)
    # upload_file büyük dosyaları otomatik parçalara böler (multipart), tek çağrı yeter
    s3.upload_file(args.dosya, args.bucket, anahtar)
    log.info("Yüklendi: %s -> s3://%s/%s", args.dosya, args.bucket, anahtar)


def indir(s3, args):
    hedef = args.hedef or os.path.basename(args.anahtar)
    s3.download_file(args.bucket, args.anahtar, hedef)
    log.info("İndirildi: s3://%s/%s -> %s", args.bucket, args.anahtar, hedef)


def listele(s3, args):
    # list_objects_v2 tek seferde en fazla 1000 nesne döner -> paginator ile hepsini dolaş
    adet, toplam = 0, 0
    for sayfa in s3.get_paginator("list_objects_v2").paginate(Bucket=args.bucket, Prefix=args.onek):
        # Bucket boşsa 'Contents' anahtarı HİÇ gelmez -> .get(..., [])
        for nesne in sayfa.get("Contents", []):
            print(f"{nesne['LastModified']:%Y-%m-%d %H:%M}  {nesne['Size']:>10} B  {nesne['Key']}")
            adet += 1
            toplam += nesne["Size"]
    log.info("%d nesne, toplam %.1f KB", adet, toplam / 1024)


def main():
    ortak = ortak_parser()
    parser = argparse.ArgumentParser(description="S3 araçları")
    alt = parser.add_subparsers(dest="komut", required=True)

    p = alt.add_parser("olustur", parents=[ortak], help="Bucket oluştur")
    p.add_argument("bucket")
    p.set_defaults(fonk=olustur)

    p = alt.add_parser("yukle", parents=[ortak], help="Dosya yükle")
    p.add_argument("bucket")
    p.add_argument("dosya")
    p.add_argument("--anahtar", help="S3'teki adı/yolu (varsayılan: dosya adı)")
    p.set_defaults(fonk=yukle)

    p = alt.add_parser("indir", parents=[ortak], help="Dosya indir")
    p.add_argument("bucket")
    p.add_argument("anahtar")
    p.add_argument("hedef", nargs="?")
    p.set_defaults(fonk=indir)

    p = alt.add_parser("listele", parents=[ortak], help="İçeriği listele")
    p.add_argument("bucket")
    p.add_argument("--onek", default="", help="Sadece bu önekle başlayanlar (ör. raporlar/)")
    p.set_defaults(fonk=listele)

    args = parser.parse_args()
    log_ayarla(args.verbose)
    s3 = oturum(args).client("s3")
    return args.fonk(s3, args)


if __name__ == "__main__":
    calistir(main)
