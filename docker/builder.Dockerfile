# Build environment for everything except the armhf root filesystem:
# kernel, rescue initramfs, GRUB (arm-efi) and the boot shim.
# Debian 12 matches the toolchain the published binaries were built with
# (gcc 12.2 for arm-linux-gnueabihf and arm-none-eabi).
FROM --platform=$BUILDPLATFORM debian:bookworm
ENV DEBIAN_FRONTEND=noninteractive
RUN dpkg --add-architecture armhf \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      build-essential bc bison flex libssl-dev libelf-dev kmod cpio rsync \
      python3 git ca-certificates curl wget xz-utils zstd file \
      device-tree-compiler \
      gcc-arm-linux-gnueabihf binutils-arm-linux-gnueabihf libc6-dev-armhf-cross \
      gcc-arm-none-eabi binutils-arm-none-eabi libnewlib-arm-none-eabi \
      gawk autoconf automake pkg-config gettext \
      osslsigncode dpkg-dev \
      libnl-3-dev:armhf libnl-genl-3-dev:armhf \
 && rm -rf /var/lib/apt/lists/*
# LLVM 23 from apt.llvm.org: the boot shim built with it is code-identical
# to the hardware-tested one (Debian 12's clang 14 is not).
RUN curl -fsSL https://apt.llvm.org/llvm-snapshot.gpg.key -o /etc/apt/trusted.gpg.d/apt.llvm.org.asc \
 && echo "deb http://apt.llvm.org/bookworm/ llvm-toolchain-bookworm-23 main" > /etc/apt/sources.list.d/llvm.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends clang-23 lld-23 \
 && rm -rf /var/lib/apt/lists/*
RUN git config --global --add safe.directory '*' \
 && git config --global user.name "lumia-2520-linux build" \
 && git config --global user.email "build@localhost"
WORKDIR /src
