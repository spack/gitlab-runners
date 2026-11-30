The image for Spack's GitLab CI on linux (x86_64_v3 and aarch64), built from a Spack
environment on top of AlmaLinux 8 (glibc 2.28).

- [`linux-gnu/base.dockerfile`](linux-gnu/base.dockerfile): the runtime base, bash,
  coreutils and glibc of AlmaLinux 8, and the builder stage. Only binutils and a few
  other tools of `/opt/view` are on PATH.
- [`linux-gnu/spack.yaml`](linux-gnu/spack.yaml): gcc@14, llvm@23 and the tools CI needs.
- [`linux-gnu/build.sh`](linux-gnu/build.sh): installs the environment in the builder
  stage and pushes it as an image with
  `spack buildcache push --base-image <base> --tag <tag> --env-view`.
- [`linux-gnu/test-ci.sh`](linux-gnu/test-ci.sh): concretizes and partly builds a
  spack-packages CI stack in the image.

[`.github/workflows/linux-gnu.yml`](.github/workflows/linux-gnu.yml) runs this on
x86_64 and aarch64 runners and publishes `ghcr.io/spack/linux-gnu:<branch>`
(multi-arch). `ghcr.io/spack/linux-gnu-cache` is the OCI build cache.
