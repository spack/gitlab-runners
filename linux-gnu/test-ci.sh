#!/bin/sh
# Reverse CI: runs spack-packages' CI in the image, mimicking the generate and build
# jobs of a stack (.ci/gitlab/.gitlab-ci.yml). Can break on spack-packages changes.
# Inputs: PACKAGES_REPOSITORY, PACKAGES_COMMIT, TARGET (x86_64_v3 or aarch64).
set -eu

# The stacks' configs depend on SPACK_CI_TARGET (.ci/gitlab/include.yaml).
export SPACK_CI_TARGET="$TARGET"
STACK="developer-tools-$TARGET-linux-gnu"
ML_STACK="ml-linux-$(uname -m)"

cd "$(mktemp -d)"

# spack-packages and the Spack commit its CI uses.
checkout() {
  git init -q "$1"
  git -C "$1" fetch -q --depth 1 "https://github.com/$2.git" "$3"
  git -C "$1" checkout -q FETCH_HEAD
}
checkout packages "$PACKAGES_REPOSITORY" "$PACKAGES_COMMIT"
set -a; . packages/.ci/env; set +a
checkout spack "$SPACK_CHECKOUT_REPO" "$SPACK_CHECKOUT_VERSION"

export PATH="$PWD/spack/bin:$PATH" SPACK_DISABLE_LOCAL_CONFIG=1 SPACK_USER_CACHE_PATH="$PWD/user-cache"

# Fail rather than hang on a slow solve (seconds per solve).
timeout=concretizer:timeout:120

# Generate job: concretize the stack with the image's compilers and clingo.
# The image's compilers are not on PATH: add its configs, which spack-packages'
# CI does not include yet.
export SPACK_ENV="$PWD/packages/stacks/$STACK"
spack config add -f /opt/ci/gcc.yaml
spack compiler find
spack audit configs
spack -c $timeout concretize -j 4 > /dev/null
test ! -d "$SPACK_USER_CACHE_PATH/bootstrap/store"

# Build jobs: a few cheap specs of the stack (C and C++, make and autotools), in
# CI's padded install tree with the relocation test projection.
specs="libtree tree patchelf gmake"
for spec in $specs; do
  hash=$(spack --color=never find -c --format '{hash}' "$spec" | awk '{print $NF}' | head -n1)
  spack config add "config:install_tree:projections:$spec/$hash:'morepadding/{architecture.platform}-{architecture.target}/{name}-{version}-{hash}'"
done
spack install --fail-fast --no-check-signature $specs

# A stack that requires %c,cxx=clang for py-jaxlib: solving that one spec is enough.
export SPACK_ENV="$PWD/packages/stacks/$ML_STACK"
spack config add -f /opt/ci/llvm.yaml
spack compiler find
spack -c $timeout spec py-jaxlib~cuda > /dev/null
