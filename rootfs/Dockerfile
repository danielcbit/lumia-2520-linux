# Lumia 2520 (RX-113) SD-card root filesystem: Debian 13 (trixie) armhf.
# Built by rootfs/build.sh from a context it assembles in work/rootfs-ctx:
#   overlay/  tools/  debs/ (patched ModemManager)  firmware/  modules/  keys/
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
      libqmi-utils rmtfs qrtr-tools tqftpserv \
      libgl1-mesa-dri libegl1 libgles2 mesa-utils mesa-utils-bin kmscube libdrm-tests \
      glmark2-es2-drm glmark2-es2-wayland labwc foot seatd xwayland \
      waybar fuzzel swaybg mako-notifier thunar gvfs mousepad libnotify-bin falkon \
      fonts-dejavu-core fonts-dejavu-mono fonts-font-awesome libglib2.0-bin adwaita-icon-theme xdg-utils \
      alsa-utils \
      gstreamer1.0-tools gstreamer1.0-plugins-base gstreamer1.0-plugins-base-apps gstreamer1.0-plugins-good gstreamer1.0-plugins-bad \
      gstreamer1.0-gl gstreamer1.0-libav ffmpeg mpv vlc v4l-utils \
 && apt-get clean && rm -rf /var/lib/apt/lists/*
# Patched ModemManager (userspace/modemmanager), held so apt keeps it.
COPY debs/ /tmp/debs/
RUN apt-get update \
 && apt-get install -y --no-install-recommends /tmp/debs/*.deb \
 && apt-mark hold modemmanager libmm-glib0 \
 && apt-get clean && rm -rf /var/lib/apt/lists/* /tmp/debs
COPY overlay/ /
COPY tools/ /tmp/tools/
COPY firmware/ /usr/lib/firmware/
COPY modules/ /usr/lib/modules/
COPY keys/ /tmp/keys/
RUN set -e; T=/tmp/tools; \
    echo lumia2520 > /etc/hostname; \
    passwd -l root; \
    useradd -m -s /bin/bash -G video,render,input,audio,sudo lumia; passwd -d lumia >/dev/null; \
    if [ -s /tmp/keys/authorized_keys ]; then \
        install -d -m 700 /root/.ssh; install -m 600 /tmp/keys/authorized_keys /root/.ssh/authorized_keys; fi; \
    # LTE platform service and helper (raw-ip bam-dmux, rmtfs -r, MSS)
    install -m 755 $T/rx113-lte/rx113-lte $T/rx113-qmi-call/rx113-qmi-call /usr/local/sbin/; \
    install -m 644 $T/rx113-lte/rx113-lte.default /etc/default/rx113-lte; \
    install -m 644 $T/rx113-lte/rx113-lte.service /etc/systemd/system/; \
    install -d /etc/systemd/system/rx113-lte.service.d; \
    printf '[Unit]\nConditionPathExists=/usr/lib/firmware/qcom/msm8974/nokia/rx113/modem.mdt\n' \
        > /etc/systemd/system/rx113-lte.service.d/10-firmware.conf; \
    # ModemManager + NetworkManager (MODE=mm)
    install -d /usr/local/share/rx113-mm; \
    install -m 644 $T/mm/78-rx113-mm.rules $T/mm/20-rx113-mm.conf $T/mm/rx113-lte.nmconnection /usr/local/share/rx113-mm/; \
    install -m 755 $T/mm/rx113-mm-switch /usr/local/sbin/; \
    install -m 644 $T/mm/78-rx113-mm.rules /etc/udev/rules.d/; \
    install -m 644 $T/mm/20-rx113-mm.conf /etc/NetworkManager/conf.d/; \
    install -d /etc/systemd/system/ModemManager.service.d; \
    printf '[Service]\n# QMI over /dev/wwan0qmi0 only: do not also probe the QRTR node\nExecStart=\nExecStart=/usr/sbin/ModemManager --test-no-qrtr --log-level=INFO\n' \
        > /etc/systemd/system/ModemManager.service.d/20-rx113.conf; \
    install -m 755 $T/nm/rx113-nm-wifi-kick /usr/local/sbin/; \
    install -m 644 $T/nm/rx113-nm-wifi-kick.service /etc/systemd/system/; \
    echo "net.ipv4.ping_group_range = 0 2147483647" > /etc/sysctl.d/60-ping-group.conf; \
    echo "precedence ::ffff:0:0/96  100" >> /etc/gai.conf; \
    # labwc desktop for user lumia
    install -d -o lumia -g lumia /home/lumia/.config/fuzzel /home/lumia/.config/foot /home/lumia/.config/mako; \
    cp -r $T/gui/labwc $T/gui/waybar /home/lumia/.config/; \
    install -m 644 $T/gui/fuzzel.ini /home/lumia/.config/fuzzel/fuzzel.ini; \
    install -m 644 $T/gui/foot.ini /home/lumia/.config/foot/foot.ini; \
    install -m 644 $T/gui/mako.config /home/lumia/.config/mako/config; \
    chown -R lumia:lumia /home/lumia/.config; \
    # video: Venus H.264 decode (docs/VIDEO.md). lumia-play = GStreamer zero-copy player,
    # lumia-vlc = VLC with the Venus options, mpv defaults to v4l2m2m-copy.
    install -m 755 $T/video/lumia-play $T/video/lumia-vlc /usr/local/bin/; \
    install -D -m 644 $T/video/mpv.conf /etc/mpv/mpv.conf; \
    install -d /usr/local/share/applications; \
    install -m 644 $T/video/lumia-play.desktop /usr/local/share/applications/; \
    sed -e 's#^Exec=/usr/bin/vlc #Exec=/usr/local/bin/lumia-vlc #' -e 's#^TryExec=.*#TryExec=/usr/local/bin/lumia-vlc#' \
        /usr/share/applications/vlc.desktop > /usr/local/share/applications/vlc.desktop; \
    grep -q '^Exec=/usr/local/bin/lumia-vlc' /usr/local/share/applications/vlc.desktop; \
    install -m 644 $T/video/mimeapps.list /etc/xdg/mimeapps.list; \
    install -d /etc/systemd/system/lumia-gui.service.d; \
    install -m 644 $T/gui/lumia-gui-dbus.conf /etc/systemd/system/lumia-gui.service.d/10-dbus-session.conf; \
    chmod 755 /usr/local/sbin/* /usr/local/bin/*; \
    systemctl enable lumia-usb-nopm.service lumia-nanokvm-net.service lumia-usb-nomass.service \
        lumia-wlan-power.service lumia-boot-ok.service lumia-gui.service lumia-gpu-watchdog.service lumia-gpu-hangrd.service lumia-gpu-hangcheck.service lumia-gpu-idle-clamp.service lumia-adsp.service seatd.service ssh.service \
        systemd-timesyncd.service systemd-networkd.service systemd-resolved.service \
        NetworkManager.service ModemManager.service rx113-lte.service rx113-nm-wifi-kick.service; \
    systemctl disable rmtfs.service tqftpserv.service wpa_supplicant.service 2>/dev/null || true; \
    systemctl mask serial-getty@ttyMSM0.service 2>/dev/null || true; \
    systemctl set-default multi-user.target; \
    for k in /usr/lib/modules/*; do [ -d "$k" ] && depmod -a "${k##*/}"; done; \
    rm -f /etc/ssh/ssh_host_*; rm -rf /tmp/tools /tmp/keys; \
    echo 'rx113-rootfs' > /etc/lumia-build
