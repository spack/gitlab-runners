#!/bin/sh
# Smoke test of the image for spack-packages' GitLab CI. Runs inside the image and
# mimics the generate and build jobs of a stack (.ci/gitlab/.gitlab-ci.yml).
# Inputs: PACKAGES_REPOSITORY, PACKAGES_COMMIT, TARGET (x86_64_v3 or aarch64).
set -eu

# The stacks' configs depend on SPACK_CI_TARGET (.ci/gitlab/include.yaml).
export SPACK_CI_TARGET="$TARGET"
STACK="developer-tools-$TARGET-linux-gnu"
ML_STACK="ml-linux-$(uname -m)"

cd "$(mktemp -d)"

# Builds should not find tools they don't depend on.
for exe in awk grep egrep fgrep sed git patch gpg gpgconf tar gzip bzip2 xz zstd unzip ar ld nm ranlib strip; do
  command -v "$exe"
done
for exe in python3 python cc gcc clang make cmake curl aws file patchelf perl m4 pkg-config xmllint find xargs which ps; do
  if command -v "$exe"; then echo "error: $exe is on PATH" >&2; exit 1; fi
done
test -z "${PKG_CONFIG_PATH-}${ACLOCAL_PATH-}${CMAKE_PREFIX_PATH-}"
test ! -e /usr/lib64/libcrypt.so

V=/opt/view
# The compiler configs that CI includes point at the install prefixes, not the view.
grep -q "prefix: /opt/spack/" /opt/ci/gcc.yaml
grep -q "prefix: /opt/spack/" /opt/ci/llvm.yaml
$V/bin/aws --version
# spack buildcache update-index uses put_object(IfMatch=...): botocore >= 1.35.70
"$SPACK_PYTHON" -c 'import clingo, boto3, botocore.session as s; assert "IfMatch" in s.get_session().get_service_model("s3").operation_model("PutObject").input_shape.members'

# clang uses Spack's gcc@14, as there is no system gcc. Both compilers must rpath
# its runtime libraries: the loader otherwise picks AlmaLinux's older libstdc++.
$V/llvm/bin/clang++ -v -fsyntax-only -x c++ /dev/null 2>&1 | grep 'Selected GCC installation'
printf '#include <iostream>\nint main() { std::cout << "hello" << std::endl; }\n' > hello.cpp
for cxx in $V/gcc/bin/g++ $V/llvm/bin/clang++; do
  $cxx -O2 hello.cpp -o hello
  readelf -d hello | grep -E 'RPATH|RUNPATH'
  ./hello
done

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

# Generate job: concretize the stack with the image's compilers and clingo.
export SPACK_ENV="$PWD/packages/stacks/$STACK"
spack compiler find
spack audit configs
spack concretize -j 4 > /dev/null
test ! -d "$SPACK_USER_CACHE_PATH/bootstrap/store"

# Build jobs: a sample of the stack, in CI's padded install tree with the
# relocation test projection.
specs="libtree tree jq ncdu tmux patchelf py-isort gmake"
for spec in $specs; do
  hash=$(spack --color=never find -c --format '{hash}' "$spec" | awk '{print $NF}' | head -n1)
  spack config add "config:install_tree:projections:$spec/$hash:'morepadding/{architecture.platform}-{architecture.target}/{name}-{version}-{hash}'"
done
spack install --fail-fast --no-check-signature $specs

# A stack that requires %c,cxx=llvm for some packages.
export SPACK_ENV="$PWD/packages/stacks/$ML_STACK"
spack compiler find
spack concretize -j 4 > /dev/null
