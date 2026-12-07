# PROD: gerçek kullanıcılar. Büyük sunucu, 2 AZ, Multi-AZ veritabanı.
# Bu projede prod SADECE plan edilir, kurulmaz (maliyet).
ortam             = "prod"
vpc_cidr          = "10.3.0.0/16"
instance_type     = "t3.small"
web_sunucu_sayisi = 2
veritabani_acik   = true
db_multi_az       = true
