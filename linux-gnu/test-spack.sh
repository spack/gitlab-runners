#!/bin/sh
# Smoke test: Spack concretizes and builds a small package with both compilers of the
# image, using its clingo and the compiler configs in /opt/ci. Runs inside the image.
# Inputs: TARGET; mounts: /spack, /spack-packages.
set -eu

cd "$(mktemp -d)"
export PATH="/spack/bin:$PATH" SPACK_DISABLE_LOCAL_CONFIG=1
export SPACK_USER_CACHE_PATH="$PWD/user-cache" SPACK_ENV="$PWD/env"

# llvm.yaml also has gcc. CI uses a padded install tree too.
mkdir env
cat > env/spack.yaml <<YAML
spack:
  include:
  - /opt/ci/llvm.yaml
  specs:
  - patchelf %c,cxx=gcc@14
  - patchelf %c,cxx=llvm
  view: false
  concretizer:
    unify: false
    reuse: false
  repos:
    builtin: /spack-packages/repos/spack_repo/builtin
  config:
    install_tree:
      root: $PWD/store
      padded_length: 256
  packages:
    all:
      require: [target=$TARGET]
YAML

spack -c concretizer:timeout:120 concretize
# The image has clingo, so Spack should not bootstrap it.
test ! -d "$SPACK_USER_CACHE_PATH/bootstrap/store"
spack install --fail-fast --no-cache
for compiler in gcc llvm; do
  "$(spack location -i "patchelf %c,cxx=$compiler")/bin/patchelf" --version
done
