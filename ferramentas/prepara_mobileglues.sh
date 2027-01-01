#!/bin/bash
# Baixa o MobileGlues da fonte e aplica os consertos de ferramentas/remendos (os mesmos do app de Android, mais os do iPhone)
set -e
cd "$(dirname "$0")/.."
r=$PWD/ferramentas/remendos m=$PWD/Natives/external/MobileGlues
git submodule update --init --depth 1 Natives/external/MobileGlues
c=MobileGlues-cpp
git -C "$m" submodule update --init --depth 1 $c/3rdparty/{xxhash,glslang,SPIRV-Cross} $c/include/ska
aplica() { git -C "$1" checkout -q . ; for p in "${@:2}"; do git -C "$1" apply --whitespace=nowarn "$r/$p"; done; }
git -C "$m" clean -fdq $c/gl
aplica "$m" mobileglues.patch mobileglues-ios.patch
aplica "$m/$c/include/ska" flat_hash_map.patch
aplica "$m/$c/3rdparty/glslang" glslang.patch
