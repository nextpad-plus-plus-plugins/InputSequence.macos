#!/bin/sh
# Builds and runs the parity test: the port against the original parser.
# ORIG points at the Windows source (dasu88/NPPInputSequence src/InputSequencePlugin.cpp).
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ORIG=${ORIG:-$HERE/../../../nppPluginsWin64/InputSequence/src/InputSequencePlugin.cpp}
OUT=${TMPDIR:-/tmp}/isq-tests
mkdir -p "$OUT"
# The SequenceSpec struct (lines 49-58) and the pure functions trim .. formatNumber
# (92-276), verbatim. Line numbers are for upstream 6db6628 (v1.5.3).
{ sed -n '49,58p' "$ORIG"; sed -n '92,276p' "$ORIG"; } > "$OUT/orig_extract.inc"
grep -q 'std::string formatNumber' "$OUT/orig_extract.inc" || { echo "extract failed: upstream moved"; exit 2; }
clang++ -std=c++17 -O1 -Wall -Wno-unused-function -I"$OUT" "$HERE/spec_parity.cpp" "$HERE/../src/SequenceSpec.cpp" -o "$OUT/spec_parity"
"$OUT/spec_parity"
