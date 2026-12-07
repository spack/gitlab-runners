# Runtime base of the linux-gnu CI image; everything else is Spack-built and
# layered on top by `spack buildcache push --base-image`. AlmaLinux 8 (glibc
# 2.28) sets the minimum glibc version for binaries built in CI.

# The image pushed by build.sh, for the `image` stage.
ARG IMAGE=scratch

# build.sh runs in this stage.
FROM docker.io/library/almalinux:8@sha256:2d0f2eb2a83cc09dbc2eb92fade4dbe8f709628149e81aa00aec70630406603b AS builder

# Runtime base: bash, coreutils, glibc. Install glibc-devel without its
# dependencies to avoid pulling in libxcrypt-devel and pkgconf, and without the
# i686 multilib packages that `dnf download` also fetches on x86_64.
RUN dnf install -y --installroot=/rootfs --releasever=8 --setopt=install_weak_deps=False \
      --setopt=tsflags=nodocs bash coreutils-single glibc-minimal-langpack \
 && dnf download -y --destdir=/tmp/rpms --arch "$(uname -m)" glibc-devel glibc-headers kernel-headers \
 && rpm --root=/rootfs --checksig /tmp/rpms/*.rpm \
 && rpm --root=/rootfs --install --nodeps --excludedocs /tmp/rpms/*.rpm \
 && dnf clean all \
 && rm -rf /tmp/rpms /rootfs/var/cache/dnf /rootfs/var/lib/dnf /rootfs/var/lib/rpm

# Expose only binutils and the tools Spack and configure scripts expect on PATH,
# not all of /opt/view.
RUN mkdir -p /rootfs/opt/ci/bin \
 && for exe in awk:gawk grep egrep fgrep sed git patch gpg gpgconf tar gzip bzip2 xz zstd unzip \
      addr2line ar as c++filt ld nm objcopy objdump ranlib readelf size strings strip; do \
      ln -s "/opt/view/bin/${exe#*:}" "/rootfs/opt/ci/bin/${exe%%:*}"; \
    done

# Override PATH set by `spack buildcache push --env-view`, and add the compiler
# configs written by build.sh (build context `out`).
FROM ${IMAGE} AS image
ENV PATH=/opt/ci/bin:/usr/bin
COPY --from=out gcc.yaml llvm.yaml /opt/ci/

FROM scratch
COPY --from=builder /rootfs /
ENV SPACK_PYTHON=/opt/view/bin/python3
