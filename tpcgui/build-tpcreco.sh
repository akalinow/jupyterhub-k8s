#!/bin/bash
# Build TPCReco for the tpcWebGUI launcher of the WarsawTPC profile (run by the build-tpcreco Job,
# inside the profile image, as the notebook user).
#   $SRC    TPCReco working copy, read-only (PV tpcreco-src-pv: host /scratch0/WarsawTPC/TPCReco),
#           built as it is, uncommitted changes included
#   $CACHE  host /scratch0/jupyterhub/tpcreco:
#             build/    cmake build directory, kept: rebuilds are incremental (first build 10-20 min)
#             install/  installation used by the notebooks (/opt/TPCReco/install)
#             home/.tpcreco/config/allowedOptions.json  options of the installed version
# SRC and CACHE are the same paths as in the notebook pods: paths are compiled into the binaries.
set -euo pipefail
C="$CACHE"
export HOME="$C/home"      # the build installs allowedOptions.json to $HOME/.tpcreco/config
mkdir -p "$C/home" "$C/build"

[ -f "$SRC/CMakeLists.txt" ] || { echo "ERROR: no TPCReco source in $SRC" >&2; exit 1; }
# the working copy belongs to another user: let git read it
VERSION=$(git -c safe.directory="$SRC" -C "$SRC" describe --always --dirty 2>/dev/null || echo unknown)
echo "==> Building TPCReco from $SRC ($VERSION)"

# a build directory configured for another source path is discarded (paths are compiled in)
if [ -f "$C/build/CMakeCache.txt" ] && ! grep -qx "CMAKE_HOME_DIRECTORY:INTERNAL=$SRC" "$C/build/CMakeCache.txt"; then
  echo "==> Build directory configured for another source: starting a clean build"
  rm -rf "$C/build" "$C/install"; mkdir -p "$C/build"
fi

cmake -S "$SRC" -B "$C/build" -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$C/install" -DBUILD_TEST=OFF
cmake --build "$C/build" --target install -j"$JOBS"
echo "$VERSION" > "$C/install/.version"
chmod -R a+rX "$C/install" "$C/home"
echo "==> Installed TPCReco $VERSION in $C/install"
