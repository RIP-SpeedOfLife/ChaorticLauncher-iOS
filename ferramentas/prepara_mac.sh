#!/bin/bash
# Ferramentas que os Macs do GitHub não têm. O ldid vem pronto, com a soma conferida.
set -e
mkdir -p "$HOME/bin"
if [ "$(uname -m)" = arm64 ]; then a=arm64 h=99b8c3052c188184e259b9c512f8ceb7c40ca89e44c99bb96b38c4bd635ff4df
else a=x86_64 h=d15baf446b7908b202210f3d852e8ba794c6fba4d7f83fe55f9db89b2a2ff9f6; fi
curl -fsSL --retry 5 --retry-delay 15 --retry-all-errors -o "$HOME/bin/ldid" "https://github.com/ProcursusTeam/ldid/releases/download/v2.1.5-procursus8/ldid_macosx_$a"
echo "$h  $HOME/bin/ldid" | shasum -a 256 -c
chmod +x "$HOME/bin/ldid"
echo "$HOME/bin" >> "$GITHUB_PATH"
command -v gmake || HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 brew install make
command -v cmake
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
