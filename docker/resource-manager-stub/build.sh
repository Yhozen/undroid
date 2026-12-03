#!/bin/sh
# SPDX-License-Identifier: MIT
# Build ../android-media-rm.dex.gz, the dex android-media.sh runs in the guest.
# Needs a JDK (javac) and d8: R8's jar, as R8_JAR=/path/to/r8.jar, or D8 as
# the command (D8=d8 for Android build-tools).
#   R8_JAR=r8-8.5.35.jar docker/resource-manager-stub/build.sh
#
# The committed android-media-rm.dex.gz was built with:
#   javac    25.0.5 (Eclipse Temurin 25.0.5+8-LTS), --release 8
#   d8       8.5.35 (R8 8.5.35 from Google's Maven, com.android.tools.r8:r8:8.5.35,
#            sha256 4733945987ee0a840fafc34080b135259e01678412e07212b23f706334290294)
#            --min-api 26
#   gzip     gzip 1.13
# Another javac or d8 builds a working dex that may differ byte for byte (the
# script says so). With these versions the output is the same every time.
set -e
here=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
if [ -z "$D8" ]; then
	[ -n "$R8_JAR" ] || { echo "set R8_JAR=/path/to/r8.jar (or D8=d8)" >&2; exit 1; }
	D8="java -cp $R8_JAR com.android.tools.r8.D8"
fi
want_javac='javac 25.0.5'
want_d8='D8 8.5.35 '
have_javac=$(javac -version 2>&1 | head -n 1)
have_d8=$($D8 --version 2>&1 | head -n 1)
echo "javac: $have_javac"
echo "d8:    $have_d8"
case "$have_d8" in "$want_d8"*) d8_ok=1 ;; *) d8_ok= ;; esac
[ "$have_javac" = "$want_javac" ] && [ -n "$d8_ok" ] ||
	echo "note: not the toolchain the committed file was built with (see above); the result may differ byte for byte" >&2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/stubs" "$work/cls" "$work/dex"
javac --release 8 -d "$work/stubs" $(find "$here/android-stubs" -name '*.java')
javac --release 8 -cp "$work/stubs" -d "$work/cls" "$here/ResourceManagerStub.java"
$D8 --min-api 26 --output "$work/dex" "$work/cls/ResourceManagerStub.class"
gzip -9nc "$work/dex/classes.dex" > "$here/../android-media-rm.dex.gz"
echo "wrote $(CDPATH= cd -- "$here/.." && pwd)/android-media-rm.dex.gz"
