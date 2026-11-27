# syntax=docker/dockerfile:1
ARG ARCADE_LINUX_BASE=debian:bookworm
FROM --platform=$BUILDPLATFORM debian:bookworm-slim AS arch-arm64-root
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl gnupg
RUN set -eu; \
    key=68B3537F39A313B3E574D06777193F152BDBE6A6; \
    archive=ArchLinuxARM-aarch64-latest.tar.gz; \
    gpg --batch --keyserver hkps://keyserver.ubuntu.com --recv-keys "$key"; \
    gpg --batch --export "$key" > /tmp/archlinuxarm.gpg; \
    curl -fLsS "https://os.archlinuxarm.org/os/$archive" -o "/tmp/$archive"; \
    curl -fLsS "https://os.archlinuxarm.org/os/$archive.sig" -o "/tmp/$archive.sig"; \
    gpgv --keyring /tmp/archlinuxarm.gpg "/tmp/$archive.sig" "/tmp/$archive"; \
    mkdir /rootfs; \
    tar -xzf "/tmp/$archive" -C /rootfs --numeric-owner --exclude='./dev/*'

FROM scratch AS arch-arm64
COPY --from=arch-arm64-root /rootfs/ /

FROM ${ARCADE_LINUX_BASE} AS build
ARG ARCADE_LINUX_DISTRO
ARG ARCADE_LINUX_ARCH
ARG ARCADE_APP_VERSION
ARG ARCADE_FLUTTER_VERSION=3.50.1
SHELL ["/bin/sh", "-eu", "-c"]
RUN case "$ARCADE_LINUX_DISTRO" in \
      Debian) apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates clang cmake curl git libgtk-3-dev libsecret-1-dev libstdc++-12-dev ninja-build pkg-config unzip xz-utils zip ;; \
      CentOS) dnf --enablerepo=crb install -y ca-certificates clang cmake gcc-c++ git gtk3-devel libsecret-devel ninja-build pkgconf-pkg-config tar unzip xz zip && dnf clean all ;; \
      Arch) pacman-key --init && \
        if [ "$ARCADE_LINUX_ARCH" = arm64 ]; then pacman-key --populate archlinuxarm; else pacman-key --populate archlinux; fi && \
        pacman -Syu --noconfirm --needed ca-certificates clang cmake gcc git gtk3 libsecret ninja pkgconf tar unzip xz zip ;; \
      *) exit 1 ;; \
    esac
RUN git clone --depth 1 --branch "$ARCADE_FLUTTER_VERSION" https://github.com/flutter/flutter.git /opt/flutter
ENV PATH="/opt/flutter/bin:${PATH}" CI=true FLUTTER_SUPPRESS_ANALYTICS=true
RUN flutter precache --linux
WORKDIR /source
COPY . .
RUN if [ "$ARCADE_LINUX_DISTRO" = Debian ]; then \
      for packaging_file in compilers/package-debian.sh compilers/debian/arcade.desktop \
        compilers/debian/local-data.sh compilers/debian/prerm \
        compilers/debian/arcade.png compilers/debian/arcade-48.png \
        compilers/debian/arcade-64.png compilers/debian/arcade-256.png; do \
        if [ ! -r "$packaging_file" ]; then \
          printf 'Falta en el contexto Docker: %s\n' "$packaging_file" >&2; exit 1; \
        fi; \
      done; \
    fi
WORKDIR /source/apps/arcade
RUN test -s config/google-oauth-desktop.json || \
    { printf '%s\n' 'Falta config/google-oauth-desktop.json en el contexto Docker.' >&2; exit 1; }
RUN flutter build linux --release --target-platform="linux-$ARCADE_LINUX_ARCH"
RUN set -eu; \
    bundle="build/linux/$ARCADE_LINUX_ARCH/release/bundle"; \
    if [ ! -s "$bundle/data/flutter_assets/config/google-oauth-desktop.json" ]; then \
      printf '%s\n' 'El bundle de Linux quedó sin el asset OAuth de Google.' >&2; exit 1; \
    fi; \
    mkdir /artifacts; \
    if [ "$ARCADE_LINUX_DISTRO" = Debian ]; then \
      sh /source/compilers/package-debian.sh "$bundle" /artifacts/bundle.deb \
        "$ARCADE_APP_VERSION" "$ARCADE_LINUX_ARCH"; \
    else \
      tar -czf /artifacts/bundle.tar.gz -C "$bundle" .; \
    fi

FROM scratch AS artifact
COPY --from=build /artifacts/ /
