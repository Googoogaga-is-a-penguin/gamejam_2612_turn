#!/bin/bash
set -euo pipefail
cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")"
mkdir -p bin
g++ -O3 -std=c++17 -mavx2 -mfma -ffast-math -fno-exceptions -fno-rtti -fPIC -shared \
    turn_native.cpp -o bin/libturn_native.so
echo "[turn_native] built bin/libturn_native.so ($(du -h bin/libturn_native.so | cut -f1))"
