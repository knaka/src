FROM archlinux:latest
ENV LANG C.UTF-8
ENV TZ UTC

# The packages that `./mise test` needs beyond the base image: diffutils for cmp(1), perl, which, and git. The whole system is upgraded with the installation, as Arch Linux does not support partial upgrades, and the cache of the packages is removed to keep the image small.
RUN pacman --sync --refresh --sysupgrade --needed --noconfirm diffutils perl which git \
  && rm -rf /var/cache/pacman/pkg/*

WORKDIR /work
