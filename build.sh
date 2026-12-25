#!/bin/sh
# Builds spectator.wasm. BTM is a checkout of ozgb/btm (for its tools folder); clang and wasm-ld (22), wasm-tools and python3 on PATH.
set -eu
cd "$(dirname "$0")"
: "${BTM:?set BTM to a checkout of ozgb/btm}"
PY=${PYTHON:-python3}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
clang --target=wasm32-unknown-unknown -mcpu=mvp -mmutable-globals -fPIC -fvisibility=hidden -ffreestanding -nostdlib -O2 -Wall -Wextra \
  -Wno-int-to-pointer-cast -Wno-pointer-to-int-cast -c src/spectator.c -o "$work/a.o"
wasm-ld --experimental-pic -shared --no-entry --import-memory --allow-undefined --export=once_a_second --export=g_game --export=g_simGlobals \
  --export=g_extTdf --export=g_blockBase --export=g_modRegion "$work/a.o" -o "$work/linked.wasm"
wasm-tools strip -a "$work/linked.wasm" -o "$work/strip.wasm"
"$PY" -I "$BTM/tools/wasm_nan.py" "$work/strip.wasm" -o "$work/nan.wasm"
"$PY" -I "$BTM/tools/wasm_fuel.py" "$work/nan.wasm" -o spectator.wasm
"$PY" -I "$BTM/tools/wasm_nan.py" spectator.wasm --check
"$PY" -I "$BTM/tools/wasm_fuel.py" spectator.wasm --check
