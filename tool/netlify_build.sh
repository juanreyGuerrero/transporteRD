#!/usr/bin/env bash
set -euo pipefail

FLUTTER_VERSION="${FLUTTER_VERSION:-3.50.3}"
FLUTTER_ARCHIVE="/tmp/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"
FLUTTER_DIR="/tmp/flutter"
FLUTTER_URL="https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz"
FLUTTER_SHA256="2e33e549e2dc61593bad95296ca55da2bae072c2d84e9c010d80a982037364ce"

if [[ ! -x "${FLUTTER_DIR}/bin/flutter" ]]; then
  curl --fail --location --silent --show-error "${FLUTTER_URL}" --output "${FLUTTER_ARCHIVE}"
  echo "${FLUTTER_SHA256}  ${FLUTTER_ARCHIVE}" | sha256sum --check --status
  tar -xJf "${FLUTTER_ARCHIVE}" -C /tmp
  rm -f "${FLUTTER_ARCHIVE}"
fi

export PATH="${FLUTTER_DIR}/bin:${PATH}"
flutter config --enable-web
flutter pub get
flutter build web --release --base-href /
