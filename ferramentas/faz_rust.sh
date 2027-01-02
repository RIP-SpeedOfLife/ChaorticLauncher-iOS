#!/bin/bash
# A peca em Rust do launcher (rust/ no repositorio do PC), num commit certo, compilada para o iPhone
set -e
cd "$(dirname "$0")/.."
commit=f83cb7f2986403d144c56bc25a3573ff3459637b
out=$PWD/Natives/resources/Frameworks/libchaortic_rust.dylib
rm -rf /tmp/chaortic-rust; mkdir /tmp/chaortic-rust; cd /tmp/chaortic-rust
git init -q; for n in 1 2 3 4 5; do git fetch -q --depth 1 https://github.com/RIP-SpeedOfLife/ChaorticLauncher $commit && break; [ $n = 5 ] && exit 1; sleep $((n * 15)); done; git checkout -q FETCH_HEAD
rustup target add aarch64-apple-ios
cd rust; IPHONEOS_DEPLOYMENT_TARGET=14.0 cargo build --release --locked --target aarch64-apple-ios
cp target/aarch64-apple-ios/release/libchaortic_rust.dylib "$out"
install_name_tool -id @rpath/libchaortic_rust.dylib "$out"
otool -L "$out"
