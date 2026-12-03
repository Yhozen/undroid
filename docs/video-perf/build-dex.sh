#!/bin/sh
# Build Bench.dex and GbBench.dex. Needs javac (Java 8+ with --release 8) and a D8/R8 jar.
# Usage: D8_JAR=/path/to/r8.jar ./build-dex.sh
set -e
cd "$(dirname "$0")"
D8_JAR=${D8_JAR:?set D8_JAR to an r8.jar or d8.jar that has com.android.tools.r8.D8}
JAVAC=${JAVAC:-javac}
JAVA=${JAVA:-java}
rm -rf out/bench-cls out/gb-cls out/bench.dex out/gbbench.dex
mkdir -p out/bench-cls out/gb-cls
"$JAVAC" --release 8 -d out/bench-cls Bench.java
"$JAVAC" --release 8 -cp stubs -sourcepath stubs -d out/gb-cls GbBench.java
"$JAVA" -cp "$D8_JAR" com.android.tools.r8.D8 --min-api 26 --output out/bench-dex out/bench-cls/Bench.class
"$JAVA" -cp "$D8_JAR" com.android.tools.r8.D8 --min-api 29 --output out/gb-dex out/gb-cls/GbBench.class
cp out/bench-dex/classes.dex out/bench.dex
cp out/gb-dex/classes.dex out/gbbench.dex
ls -la out/bench.dex out/gbbench.dex
