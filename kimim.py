"""
kimim.py — AWS'ye kim olarak bağlandığımı ve bu bölgedeki sunucuları gösterir.

Neden ilk bu?  Büyük script yazmadan önce "boto3 kurulu mu, kimlik bulunuyor mu, doğru bölgeye mi
bakıyorum?" sorularını tek seferde cevaplar. Burada hata varsa sorun kodda değil ortamdadır.

  python kimim.py
  python kimim.py --region eu-central-1      # bilerek boz: boş liste, hata YOK
  python kimim.py --profile otomasyon
"""
import argparse
import logging

from ortak import calistir, log_ayarla, oturum, ortak_parser, tag_sozlugu


def main():
    args = argparse.ArgumentParser(description=__doc__.splitlines()[1],
                                   parents=[ortak_parser()]).parse_args()
    log_ayarla(args.verbose)
    s = oturum(args)

    # STS = Security Token Service. get_caller_identity hiçbir izin istemez: "ben kimim?"
    kimlik = s.client("sts").get_caller_identity()
    print(f"Hesap : {kimlik['Account']}")
    print(f"Kimlik: {kimlik['Arn']}")
    print(f"Bölge : {args.region}\n")

    # client = AWS API'sine birebir kapı; cevaplar sözlük (dict) olarak gelir
    ec2 = s.client("ec2")
    sayac = 0
    # Cevabın yapısı: Reservations -> Instances -> sunucu. Aynı anda başlatılan sunucular
    # bir "rezervasyon" altında toplanır; bu yüzden iç içe iki döngü.
    for sayfa in ec2.get_paginator("describe_instances").paginate():
        for rezervasyon in sayfa["Reservations"]:
            for sunucu in rezervasyon["Instances"]:
                etiket = tag_sozlugu(sunucu.get("Tags"))
                print(f"{sunucu['InstanceId']}  {sunucu['State']['Name']:<10} "
                      f"{sunucu['InstanceType']:<10} {etiket.get('Name', '-')}")
                sayac += 1
    logging.info("%d sunucu bulundu.", sayac)


if __name__ == "__main__":
    calistir(main)
