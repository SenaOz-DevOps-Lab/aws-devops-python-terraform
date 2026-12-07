#!/bin/bash
# Test sunucusu açılış scripti (user-data): sunucu İLK açılışta bunu root olarak çalıştırır.
# Amaç: cpu_watcher.py'yi denemek için CPU'yu kendiliğinden %100'e çıkarmak (SSH'a gerek kalmasın).
set -e
apt-get update -y
apt-get install -y stress-ng

# per-boot klasöründeki scriptler HER açılışta çalışır (user-data sadece ilk açılışta).
# Böylece ec2_control.py ile durdurup başlattığında yük testi yeniden başlar.
cat > /var/lib/cloud/scripts/per-boot/yuk.sh <<'YUK'
#!/bin/bash
# 10 dakika sakin (CPU normal görünsün), sonra 20 dakika bütün çekirdeklerde tam yük
( sleep 600; stress-ng --cpu 0 --timeout 20m ) > /var/log/yuk.log 2>&1 &
YUK
chmod +x /var/lib/cloud/scripts/per-boot/yuk.sh

# İlk açılışta per-boot aşaması geçmiş oluyor, o yüzden bir kez elle başlatıyoruz
/var/lib/cloud/scripts/per-boot/yuk.sh
