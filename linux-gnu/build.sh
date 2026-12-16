#!/bin/sh
# Runs in the builder stage of base.dockerfile. Inputs: REGISTRY, CACHE_REPO,
# TAG, TARGET, BASE, GITHUB_ACTOR, GITHUB_TOKEN; mounts: /spack, /spack-packages,
# /out (writes gcc.yaml and llvm.yaml there).
set -eu

# AlmaLinux's gcc 8.5 and what Spack needs to run. libstdc++-static (for gcc's
# bootstrap) is in powertools.
dnf install -y --setopt=install_weak_deps=False --enablerepo=powertools \
  binutils bzip2 diffutils file findutils gcc gcc-c++ git gzip libstdc++-static \
  make patch python3 tar unzip xz

mkdir /env
cp "$(dirname "$0")/spack.yaml" /env
export PATH="/spack/bin:$PATH" SPACK_ENV=/env

# Generic microarchitecture, not the runner's (e.g. neoverse_n2 / zen4).
spack config add "packages:all:require:[target=$TARGET]"
# Packages are pushed as soon as they are built, so a re-run resumes.
spack mirror add --unsigned --autopush \
  --oci-username-variable GITHUB_ACTOR --oci-password-variable GITHUB_TOKEN \
  cache "oci://$REGISTRY/$CACHE_REPO"
# PR builds also read from the post-merge cache without pushing to it.
if [ "$CACHE_REPO" != linux-gnu-cache ]; then
  spack mirror add --unsigned \
    --oci-username-variable GITHUB_ACTOR --oci-password-variable GITHUB_TOKEN \
    upstream "oci://$REGISTRY/linux-gnu-cache"
fi

spack concretize
# A package's own `require` would take precedence over the one for `all`.
test "$(spack --color=never find -c --format '{target}' | awk '!/^==>/ && NF {print $NF}' | sort -u)" = "$TARGET"
spack install --fail-fast

# Compiler configs for CI, with the install prefixes rather than the view as external
# prefixes, so that their hashes change when the compilers do.
fmt() { spack --color=never find --format "$1" "$2" | awk '!/^==>/ && NF'; }
gcc=$(fmt '{prefix}' gcc@14)
llvm=$(fmt '{prefix}' llvm)
cat > /out/gcc.yaml <<YAML
packages:
  gcc:
    externals:
    - spec: $(fmt '{name}{@version} {variants.languages}' gcc@14)
      prefix: $gcc
      extra_attributes:
        compilers:
          c: $gcc/bin/gcc
          cxx: $gcc/bin/g++
          fortran: $gcc/bin/gfortran
YAML
cat > /out/llvm.yaml <<YAML
packages:
  llvm:
    externals:
    - spec: $(fmt '{name}{@version}{variants.clang}{variants.clang_tools_extra}{variants.flang}{variants.lld}{variants.lldb}' llvm)
      prefix: $llvm
      dependencies:
      - spec: $(fmt '{name}{@version}' gcc@14)
        deptypes: build
        virtuals: c,cxx
      extra_attributes:
        compilers:
          c: $llvm/bin/clang
          cxx: $llvm/bin/clang++
YAML
# Also gcc, so that llvm's dependency resolves within the file: `spack compiler find`
# reads each configuration scope on its own.
tail -n +2 /out/gcc.yaml >> /out/llvm.yaml

# Push the image (base, runtime closure layers, and view) to the cache repository.
spack buildcache push --without-build-dependencies --base-image "$BASE" --tag "$TAG" --env-view cache
