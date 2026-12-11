#!/bin/sh
# hanoip WiFi (WCN3990) bring-up — runs ON THE PHONE (postmarketOS, /dev/sdb24).
#
# The WCN3990 WiFi firmware runs on the modem DSP (MPSS), not on a WPSS:
#   MPSS boots modem.mdt -> fetches wlanmdsp.mbn via tqftpserv -> talks QMI to
#   ath10k_snoc. It also needs rmtfs (its EFS/calibration), the in-kernel
#   pd-mapper (CONFIG_QCOM_PD_MAPPER=y, sm7150_domains has mpss_wlan_pd) and the
#   kernel QRTR stack.
#
# Prerequisites on the rootfs:
#   * /lib/firmware/qcom/sm7150/motorola/hanoip/{modem.mbn,modem.b*,wlanmdsp.mbn}
#     (from the stock `modem` partition, /image/)
#   * /lib/firmware/ath10k/WCN3990/hw1.0/{firmware-5.bin,board.bin}   (board.bin
#     is the stock bdwlan.bin; do NOT ship linux-firmware's generic board-2.bin)
#   * tqftpserv, rmtfs, libqrtr (Alpine `community`)
#
# NOTE: the modem has auto_boot=false, so it must be started from userspace.
# NOTE: rmtfs wants the plain partition name `fsg`; hanoip has fsg_a/fsg_b (A/B).

LOG=/root
RPROC_MODEM=""

for r in /sys/class/remoteproc/remoteproc*; do
	[ "$(cat "$r/name" 2>/dev/null)" = "modem" ] && RPROC_MODEM="$r"
done
[ -n "$RPROC_MODEM" ] || { echo "no modem remoteproc"; exit 1; }

# stop anything from a previous run
for p in $(pgrep -f "/usr/bin/tqftpserv"); do kill "$p" 2>/dev/null; done
for p in $(pgrep -f "/usr/bin/rmtfs"); do kill "$p" 2>/dev/null; done
echo stop > "$RPROC_MODEM/state" 2>/dev/null
sleep 1

# stock partitions: modem firmware + the modem's persist store (HOB/DHOB/NV)
mkdir -p /mnt/modem /mnt/persist
mountpoint -q /mnt/modem   || mount -o ro /dev/disk/by-partlabel/modem_a   /mnt/modem   2>/dev/null
mountpoint -q /mnt/persist || mount -o ro /dev/disk/by-partlabel/persist   /mnt/persist 2>/dev/null

# seed the modem "readwrite" store (tqftpserv) from the stock persist data;
# without its HOB/DHOB the WLAN firmware aborts ("blank dhob in trusted mode").
if [ -d /mnt/persist/rfs/msm/mpss ]; then
	rm -rf /var/lib/tqftpserv
	mkdir -p /var/lib/tqftpserv
	cp -a /mnt/persist/rfs/msm/mpss/. /var/lib/tqftpserv/ 2>/dev/null
fi

# rmtfs looks up the plain partition name; fsg is A/B on this device
[ -e /dev/disk/by-partlabel/fsg ] || ln -sf fsg_a /dev/disk/by-partlabel/fsg

/usr/bin/tqftpserv -d > "$LOG/tqftp.log" 2>&1 &
/usr/bin/rmtfs -P -v     > "$LOG/rmtfs.log" 2>&1 &
sleep 1

echo start > "$RPROC_MODEM/state"
echo "modem started ($(date))"
