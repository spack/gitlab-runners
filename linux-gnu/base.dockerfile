# Runtime base of the linux-gnu CI image; everything else is Spack-built and
# layered on top by `spack buildcache push --base-image`. AlmaLinux 8's glibc
# 2.28 is the floor of whatever CI builds in this image: do not upgrade it here.

# The image pushed by build.sh, for the `image` stage.
ARG IMAGE=scratch

# build.sh runs in this stage.
FROM docker.io/library/almalinux:8@sha256:2d0f2eb2a83cc09dbc2eb92fade4dbe8f709628149e81aa00aec70630406603b AS builder

# Runtime base: bash, coreutils, glibc. glibc-devel without its dependencies, so
# no libxcrypt-devel and pkgconf.
RUN dnf install -y --installroot=/rootfs --releasever=8 --setopt=install_weak_deps=False \
      --setopt=tsflags=nodocs bash coreutils-single glibc-minimal-langpack \
 && dnf download -y --destdir=/tmp/rpms glibc-devel glibc-headers kernel-headers \
 && rpm --root=/rootfs --install --nodeps --excludedocs /tmp/rpms/*.rpm \
 && dnf clean all \
 && rm -rf /tmp/rpms /rootfs/var/cache/dnf /rootfs/var/lib/dnf /rootfs/var/lib/rpm

# PATH: what Spack and configure scripts need, and binutils like a system
# toolchain. The rest of /opt/view isn't on it.
RUN mkdir -p /rootfs/opt/ci/bin \
 && for exe in awk:gawk grep sed git patch gpg gpgconf tar gzip bzip2 xz zstd unzip \
      addr2line ar as c++filt ld nm objcopy objdump ranlib readelf size strings strip; do \
      ln -s "/opt/view/bin/${exe#*:}" "/rootfs/opt/ci/bin/${exe%%:*}"; \
    done

# The system CA bundle, for e.g. go's module downloads.
RUN mkdir -p /rootfs/etc/pki/tls/certs /rootfs/etc/ssl \
 && ln -s /opt/view/share/cacert.pem /rootfs/etc/pki/tls/certs/ca-bundle.crt \
 && ln -s ../pki/tls/certs /rootfs/etc/ssl/certs

# `buildcache push --env-view` puts the bin directories of the view on PATH.
FROM ${IMAGE} AS image
ENV PATH=/opt/ci/bin:/usr/bin

FROM scratch
COPY --from=builder /rootfs /
ENV SPACK_PYTHON=/opt/view/bin/python3
