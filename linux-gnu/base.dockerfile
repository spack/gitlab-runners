# Runtime base of the linux-gnu CI image; everything else is Spack-built and
# layered on top by `spack buildcache push --base-image`. AlmaLinux 8's glibc
# 2.28 is the floor of whatever CI builds in this image: do not upgrade it here.

# build.sh runs in this stage (`--target builder`), which also assembles the
# runtime base in /rootfs.
FROM docker.io/library/almalinux:8@sha256:2d0f2eb2a83cc09dbc2eb92fade4dbe8f709628149e81aa00aec70630406603b AS builder

# The runtime base has no tools that builds could pick up without depending on
# them: bash, coreutils and glibc (like almalinux/8-micro), plus the headers, crt
# objects and linker scripts of glibc for the Spack-built gcc. These are added
# without their dependencies, which would bring libxcrypt-devel and pkgconf.
RUN dnf install -y --installroot=/rootfs --releasever=8 --setopt=install_weak_deps=False \
      --setopt=tsflags=nodocs bash coreutils-single glibc-minimal-langpack \
 && dnf download -y --destdir=/tmp/rpms glibc-devel glibc-headers kernel-headers \
 && rpm --root=/rootfs --install --nodeps --excludedocs /tmp/rpms/*.rpm \
 && dnf clean all \
 && rm -rf /tmp/rpms /rootfs/var/cache/dnf /rootfs/var/lib/dnf /rootfs/var/lib/rpm

# PATH has only the tools that Spack runs itself and that configure scripts take
# for granted. The rest of the view (compilers, python3, curl, aws, ...) is used
# by absolute path.
RUN mkdir -p /rootfs/opt/ci/bin \
 && for exe in awk:gawk grep sed git patch gpg gpgconf tar gzip bzip2 xz zstd unzip; do \
      ln -s "/opt/view/bin/${exe#*:}" "/rootfs/opt/ci/bin/${exe%%:*}"; \
    done

FROM scratch
COPY --from=builder /rootfs /
# The view adds no PATH, PKG_CONFIG_PATH etc. (prefix_inspections in spack.yaml).
ENV PATH=/opt/ci/bin:/usr/bin SPACK_PYTHON=/opt/view/bin/python3
