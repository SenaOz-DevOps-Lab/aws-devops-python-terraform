# main.tf — Kök modül: sadece modülleri çağırır ve aralarında veri taşır.
#
#   module.ag ──vpc_id, public_subnetler──► module.web ──web_sg_id──► module.veritabani (prod'da)
#           └─────────── private_subnetler ──────────────────────────►
#
# Bir modül diğerinin içine doğrudan bakamaz; her şey output -> variable yoluyla akar.

locals {
  # Bütün kaynak adlarına ortam eklenir: sena-lab-dev-vpc, sena-lab-test-vpc...
  # Eklenmeseydi iki ortam aynı adı almaya çalışır, "already exists" hatası verirdi.
  ad = "${var.proje}-${var.ortam}"
}

module "ag" {
  source   = "./modules/ag"
  ad       = local.ad
  vpc_cidr = var.vpc_cidr
}

module "web" {
  source        = "./modules/web"
  ad            = local.ad
  baslik        = "${var.proje} · ${upper(var.ortam)}"
  vpc_id        = module.ag.vpc_id
  subnetler     = module.ag.public_subnetler
  instance_type = var.instance_type
  sunucu_sayisi = var.web_sunucu_sayisi
}

module "veritabani" {
  source = "./modules/veritabani"
  # count ile modül açılıp kapanır: false -> 0 kopya (hiç kurulmaz), true -> 1 kopya
  count = var.veritabani_acik ? 1 : 0

  ad             = local.ad
  vpc_id         = module.ag.vpc_id
  subnet_idler   = values(module.ag.private_subnetler)
  web_sg_id      = module.web.web_sg_id
  instance_class = var.db_instance_class
  multi_az       = var.db_multi_az
}
