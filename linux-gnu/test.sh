#!/bin/sh
# Checks of the image itself: PATH, compilers and CI tools. Runs inside the image.
set -eu

cd "$(mktemp -d)"

# Builds should not find tools they don't depend on. /opt/ci/bin has the ones they do.
for exe in /opt/ci/bin/*; do
  test -x "$exe" || { echo "error: $exe is a dangling link" >&2; exit 1; }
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
