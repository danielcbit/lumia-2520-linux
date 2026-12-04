# Lumia 2520 (RX-113) SD-card root filesystem: Debian 13 (trixie) armhf.
# Built by rootfs/build.sh from a context it assembles in work/rootfs-ctx:
#   overlay/  tools/  firmware/  modules/  keys/
FROM --platform=linux/arm/v7 debian:trixie
ENV DEBIAN_FRONTEND=noninteractive
RUN sed -i 's/^Components: main$/Components: main non-free-firmware/' /etc/apt/sources.list.d/debian.sources \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      systemd systemd-sysv systemd-timesyncd systemd-resolved udev dbus kmod procps iproute2 iputils-ping \
      openssh-server ca-certificates less nano vim-tiny curl wget rsync zstd file sudo \
      e2fsprogs dosfstools util-linux usbutils i2c-tools gpiod evtest \
      wpasupplicant iw wireless-regdb iperf3 network-manager polkitd \
      firmware-atheros firmware-qcom-soc \
 && apt-get clean && rm -rf /var/lib/apt/lists/*
COPY overlay/ /
COPY tools/ /tmp/tools/
COPY firmware/ /usr/lib/firmware/
COPY modules/ /usr/lib/modules/
COPY keys/ /tmp/keys/
RUN set -e; T=/tmp/tools; \
    echo lumia2520 > /etc/hostname; \
    passwd -l root; \
    useradd -m -s /bin/bash -G video,render,input,sudo lumia; passwd -d lumia >/dev/null; \
    if [ -s /tmp/keys/authorized_keys ]; then \
        install -d -m 700 /root/.ssh; install -m 600 /tmp/keys/authorized_keys /root/.ssh/authorized_keys; fi; \
    install -m 755 $T/nm/rx113-nm-wifi-kick /usr/local/sbin/; \
    install -m 644 $T/nm/rx113-nm-wifi-kick.service /etc/systemd/system/; \
    echo "net.ipv4.ping_group_range = 0 2147483647" > /etc/sysctl.d/60-ping-group.conf; \
    echo "precedence ::ffff:0:0/96  100" >> /etc/gai.conf; \
    chmod 755 /usr/local/sbin/*; \
    systemctl enable lumia-usb-nopm.service lumia-nanokvm-net.service lumia-usb-nomass.service \
        lumia-wlan-power.service lumia-boot-ok.service ssh.service \
        systemd-timesyncd.service systemd-networkd.service systemd-resolved.service \
        NetworkManager.service rx113-nm-wifi-kick.service; \
    systemctl disable wpa_supplicant.service 2>/dev/null || true; \
    systemctl mask serial-getty@ttyMSM0.service 2>/dev/null || true; \
    systemctl set-default multi-user.target; \
    for k in /usr/lib/modules/*; do [ -d "$k" ] && depmod -a "${k##*/}"; done; \
    rm -f /etc/ssh/ssh_host_*; rm -rf /tmp/tools /tmp/keys; \
    echo 'rx113-rootfs' > /etc/lumia-build
