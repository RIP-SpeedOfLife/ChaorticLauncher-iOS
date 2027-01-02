#!/bin/bash
# JIT sem outro app: compila o StikJIT (codigo aberto, MPL-2.0, num commit certo) com Natives/jit
# e deixa prontos a biblioteca e o ajudante em Natives/resources
set -e
cd "$(dirname "$0")/.."
raiz=$PWD commit=a9ccad90c7a8cb547f77ff338890e6633a65ac43
t=/tmp/stikjit; rm -rf $t; mkdir $t; cd $t
git init -q; for n in 1 2 3 4 5; do git fetch -q --depth 1 https://github.com/StikDebug/StikJIT $commit && break; [ $n = 5 ] && exit 1; sleep $((n * 15)); done; git checkout -q FETCH_HEAD
# Com a memoria estendida do iPhone os enderecos passam de 9 digitos: usa 12
python3 - <<'P'
p = "Sources/ScriptRunner.swift"; s = open(p).read()
for a, b in (("jitPageCommandLength = 19", "jitPageCommandLength = 22"), ("for nibble in 0..<9 {", "for nibble in 0..<12 {"), ("(8 - nibble) * 4", "(11 - nibble) * 4"),
             *((f"buffer[start + {n}]", f"buffer[start + {n + 3}]") for n in (16, 15, 14, 13, 12, 11)), ("hashIndex: start + 16", "hashIndex: start + 19")):
    assert s.count(a) == 1, a
    s = s.replace(a, b)
open(p, "w").write(s)
P
sdk=$(xcrun --sdk iphoneos --show-sdk-path) alvo=arm64-apple-ios17.4
saida=$raiz/Natives/resources/Frameworks/libchaosjit.dylib
xcrun --sdk iphoneos swiftc -sdk "$sdk" -target $alvo -swift-version 5 -O -whole-module-optimization -module-name ChaosJIT \
  -emit-library -o "$saida" Sources/*.swift "$raiz/Natives/jit/ChaosJIT.swift" -I idevice -I iokit -L idevice \
  -Xlinker -hidden-lidevice_ffi -Xlinker -dead_strip -Xlinker -install_name -Xlinker @rpath/libchaosjit.dylib \
  -framework JavaScriptCore -framework Network -framework Security -framework CFNetwork -framework SystemConfiguration -framework IOKit
strip -x "$saida"; otool -L "$saida"; nm -gU "$saida" | grep chaos_jit
x=$raiz/Natives/resources/PlugIns/ChaorticJIT.appex; rm -rf "$x"; mkdir -p "$x"; cp "$raiz/Natives/jit/Info.plist" "$x/"
xcrun --sdk iphoneos clang -isysroot "$sdk" -target $alvo -fobjc-arc -Os -fapplication-extension -e _NSExtensionMain \
  -framework Foundation -o "$x/ChaorticJIT" "$raiz/Natives/jit/ajudante.m"
mkdir -p "$raiz/Natives/resources/licencas"; cp LICENSE "$raiz/Natives/resources/licencas/StikJIT-MPL-2.0.txt"
ls -la "$saida" "$x"
