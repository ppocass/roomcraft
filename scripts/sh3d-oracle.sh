#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

CACHE_DIR="${HOME}/.cache/roomcraft/sh3d"
SH3D_VERSION="7.5"
SH3D_TGZ_URL="https://sourceforge.net/projects/sweethome3d/files/SweetHome3D/SweetHome3D-${SH3D_VERSION}/SweetHome3D-${SH3D_VERSION}-linux-x64.tgz/download"
SH3D_TGZ_PATH="${CACHE_DIR}/SweetHome3D-${SH3D_VERSION}-linux-x64.tgz"
SH3D_LIB_DIR="${CACHE_DIR}/SweetHome3D-${SH3D_VERSION}/lib"
SH3D_JAR="${SH3D_LIB_DIR}/SweetHome3D.jar"
CLASSES_DIR="${CACHE_DIR}/classes-$(printf %s "$REPO_ROOT" | md5sum | cut -c1-8)"
ORACLE_SRC="${REPO_ROOT}/tools/sh3d-oracle/src/Oracle.java"
ORACLE_CLASS="${CLASSES_DIR}/Oracle.class"

mkdir -p "$CACHE_DIR" "$CLASSES_DIR"

if [ ! -f "$SH3D_JAR" ]; then
  if [ ! -f "$SH3D_TGZ_PATH" ]; then
    curl -fL -o "$SH3D_TGZ_PATH" "$SH3D_TGZ_URL"
  fi
  tar -xzf "$SH3D_TGZ_PATH" -C "$CACHE_DIR"
fi

find_javac() {
  if command -v javac >/dev/null 2>&1; then
    command -v javac
    return 0
  fi
  for candidate in "${HOME}"/dev/jdk/*/bin/javac /usr/lib/jvm/*/bin/javac; do
    if [ -x "$candidate" ]; then
      echo "$candidate"
      return 0
    fi
  done
  return 1
}

if [ ! -f "$ORACLE_CLASS" ] || [ "$ORACLE_SRC" -nt "$ORACLE_CLASS" ]; then
  JAVAC_BIN="$(find_javac)" || {
    echo '{"ok":false,"error":"javac not found"}'
    exit 2
  }
  "$JAVAC_BIN" -cp "${SH3D_LIB_DIR}/*" -d "$CLASSES_DIR" "$ORACLE_SRC"
fi

exec java -Djava.awt.headless=true -cp "${CLASSES_DIR}:${SH3D_LIB_DIR}/*" Oracle "$@"
