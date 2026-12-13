FROM archlinux:latest
ENV LANG C.UTF-8
ENV TZ UTC

# diffutils gives cmp(1). The whole system is upgraded with the installation, as Arch Linux does not support partial upgrades, and the cache of the packages is removed to keep the image small.
RUN pacman --sync --refresh --sysupgrade --needed --noconfirm diffutils perl which git \
  && rm -rf /var/cache/pacman/pkg/*

WORKDIR /work
