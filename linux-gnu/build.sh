#!/bin/sh
# Runs in the builder stage of base.dockerfile. Inputs: REGISTRY, CACHE_REPO,
# TAG, TARGET, BASE, GITHUB_ACTOR, GITHUB_TOKEN; mounts: /spack, /spack-packages.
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

# Push the image (base, runtime closure layers, and view) to the cache repository.
spack buildcache push --without-build-dependencies --base-image "$BASE" --tag "$TAG" --env-view cache
