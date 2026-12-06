#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Lorenz Zhao
#
# Build the Debian/Ubuntu package (.deb) from the Linux program folder that
# packaging/linux/build.sh put into release/ (abfindungsoptimierer-<version>-linux-x86_64.tar.gz).
#
#   packaging/linux/build-deb.sh            (run after packaging/linux/build-in-docker.sh)
#
# No network access and no root rights needed (fakeroot). The program folder (PyInstaller, with its
# own Python, Qt and licence folder) is installed to /opt/abfindungsoptimierer; /usr/bin gets two small
# start scripts, and the menu entry, icons, appdata and the Debian copyright file go to the usual places.
# The .deb is added to release/SHA256SUMS.txt.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"
NAME=abfindungsoptimierer
OUT="$ROOT/release"
TARBALL="$(ls "$OUT"/$NAME-*-linux-x86_64.tar.gz 2>/dev/null | sort -V | tail -1)"
[ -n "$TARBALL" ] || { echo "missing $OUT/$NAME-<version>-linux-x86_64.tar.gz: run packaging/linux/build-in-docker.sh first" >&2; exit 1; }
VERSION="$(basename "$TARBALL" | sed "s/^$NAME-\(.*\)-linux-x86_64\.tar\.gz$/\1/")"
PY_VERSION="$(sed -n 's/^version = "\(.*\)"/\1/p' pyproject.toml | head -1)"
[ "$VERSION" = "$PY_VERSION" ] || { echo "the program folder is version $VERSION, pyproject.toml says $PY_VERSION: rebuild first" >&2; exit 1; }
command -v dpkg-deb >/dev/null && command -v fakeroot >/dev/null || { echo "needs dpkg-deb and fakeroot" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf -- "${WORK:?}"' EXIT
D="$WORK/deb"
mkdir -p "$D/DEBIAN" "$D/opt" "$D/usr/bin" "$D/usr/share/applications" "$D/usr/share/metainfo" \
         "$D/usr/share/doc/$NAME" "$D/usr/share/icons/hicolor/scalable/apps"

# 1. the program folder
tar -xzf "$TARBALL" -C "$D/opt"
[ -x "$D/opt/$NAME/$NAME" ] && [ -d "$D/opt/$NAME/licenses" ] || { echo "unexpected layout of $TARBALL" >&2; exit 1; }

# 2. start scripts (the PyInstaller launcher finds its _internal folder next to itself)
for exe in "$NAME" "$NAME-cli"; do
    cat > "$D/usr/bin/$exe" <<SCRIPT
#!/bin/sh
exec /opt/$NAME/$exe "\$@"
SCRIPT
    chmod 755 "$D/usr/bin/$exe"
done

# 3. menu entry, icons, appdata
install -m 0644 packaging/linux/$NAME.desktop "$D/usr/share/applications/$NAME.desktop"
sed "s/@VERSION@/$VERSION/" packaging/linux/$NAME.appdata.xml > "$D/usr/share/metainfo/$NAME.appdata.xml"
for size in 16 24 32 48 64 128 256 512; do
    install -Dm0644 "packaging/icons/app-icon-$size.png" "$D/usr/share/icons/hicolor/${size}x${size}/apps/$NAME.png"
done
install -m 0644 abfindung/resources/app-icon.svg "$D/usr/share/icons/hicolor/scalable/apps/$NAME.svg"

# 4. documentation and Debian copyright file (machine-readable format 1.0)
install -m 0644 LICENSE "$D/usr/share/doc/$NAME/LICENSE"
install -m 0644 THIRD_PARTY_NOTICES.txt "$D/usr/share/doc/$NAME/THIRD_PARTY_NOTICES.txt"
install -m 0644 README.md "$D/usr/share/doc/$NAME/README.md"
cat > "$D/usr/share/doc/$NAME/copyright" <<EOF
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: $NAME
Source: https://github.com/lorenzzhao/abfindungsoptimierer
Comment: The program folder in /opt/$NAME bundles third-party components (Python, Qt for Python
 with Qt under the LGPL-3, matplotlib, NumPy, lxml, ReportLab, Pillow and others) under their own
 licenses. Their license texts, the exact versions and where their source code is offered are in
 /opt/$NAME/licenses/ and in THIRD_PARTY_NOTICES.txt. The complete source code of this program and
 of the LGPL components is offered on https://github.com/lorenzzhao/abfindungsoptimierer/releases .

Files: *
Copyright: 2026 Lorenz Zhao
License: GPL-3+
 This program is free software: you can redistribute it and/or modify it under the terms of the
 GNU General Public License as published by the Free Software Foundation, either version 3 of the
 License, or (at your option) any later version.
 .
 This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without
 even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU
 General Public License for more details.
 .
 On Debian systems, the complete text of the GNU General Public License version 3 can be found in
 /usr/share/common-licenses/GPL-3.
EOF

# 5. permissions: normal modes whatever the build user's umask is, executables stay executable
find "$D" -type d -exec chmod 755 {} +
find "$D" -type f ! -perm /111 -exec chmod 644 {} +
find "$D" -type f -perm /111 -exec chmod 755 {} +

# 6. control file. The program folder is built on AlmaLinux 8 (glibc 2.28) and brings Qt, Python and the
#    XCB utility libraries with it; the rest comes from the system.
SIZE=$(du -sk "$D/opt" "$D/usr" | awk '{s+=$1} END {print s}')
cat > "$D/DEBIAN/control" <<EOF
Package: $NAME
Version: $VERSION
Section: misc
Priority: optional
Architecture: amd64
Depends: libc6 (>= 2.28), libstdc++6, libgcc-s1, libatomic1, libglib2.0-0, libgl1, libegl1, libfontconfig1, libfreetype6, libdbus-1-3, libx11-6, libx11-xcb1, libxcb1, libwayland-client0, libwayland-cursor0, libwayland-egl1
Installed-Size: $SIZE
Maintainer: Lorenz Zhao <22219009+lorenzzhao@users.noreply.github.com>
Homepage: https://github.com/lorenzzhao/abfindungsoptimierer
Description: planning of severance pay, exit date, unemployment benefit and taxes (Germany)
 Local desktop program (Qt) for planning a severance payment (Abfindung), the exit date,
 unemployment benefit (ALG I), health insurance and income tax under German law, with an
 explanation of every calculated value, an optimiser and a PDF report. It does not replace tax
 or legal advice; all results are model calculations. No network access, no telemetry.
 .
 Command line: abfindungsoptimierer-cli. The package contains its own Python and Qt in
 /opt/$NAME.
EOF

# 7. build (dpkg-deb overwrites an existing file), check, record the checksum
DEB="$OUT/${NAME}_${VERSION}_amd64.deb"
fakeroot dpkg-deb --build --root-owner-group -Zxz "$D" "$DEB" >/dev/null
dpkg-deb --info "$DEB" | sed -n '1,12p'
if [ -f "$OUT/SHA256SUMS.txt" ]; then
    grep -v "_amd64.deb" "$OUT/SHA256SUMS.txt" > "$WORK/sums" || true
    (cd "$OUT" && sha256sum "$(basename "$DEB")") >> "$WORK/sums"
    cp "$WORK/sums" "$OUT/SHA256SUMS.txt"
fi
echo "built: $DEB ($(du -h "$DEB" | cut -f1))"
