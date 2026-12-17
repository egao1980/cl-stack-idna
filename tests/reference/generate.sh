#!/usr/bin/env bash
# Regenerate tests/data/icu4j-79.1.tsv from ICU4J 79.1 (Unicode 18.0, same as IdnaTestV2 18.0.0).
# Needs a JDK and coursier (brew install openjdk coursier).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
data="$here/../data"
jar="$(coursier fetch com.ibm.icu:icu4j:79.1)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
javac -encoding UTF-8 -cp "$jar" -d "$out" "$here/IcuIdna.java"
java -Dfile.encoding=UTF-8 -cp "$jar:$out" IcuIdna \
  "$data/IdnaTestV2-18.0.0.txt" "$data/extra-inputs.txt" > "$data/icu4j-79.1.tsv"
wc -l "$data/icu4j-79.1.tsv"
