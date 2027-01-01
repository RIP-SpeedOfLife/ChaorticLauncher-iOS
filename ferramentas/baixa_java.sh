#!/bin/bash
# Java para iOS (feito pelo Amethyst). O servidor deles corta muitas conexoes: insiste ate vir inteiro.
mkdir -p depends && cd depends || exit 1
for j in 8 17 21 25; do
  ls jre$j-*.tar.xz >/dev/null 2>&1 && continue
  for vez in $(seq 60); do
    curl -fsSL -C - --connect-timeout 20 --speed-time 30 --speed-limit 1000 -o jre$j.zip \
      "https://assets.angelauramc.dev/openjdk/ios-arm64/jre$j-ios-aarch64.zip" && unzip -tq jre$j.zip && break
    unzip -tq jre$j.zip >/dev/null 2>&1 && break
    sleep 2
  done
  unzip -oq jre$j.zip && rm jre$j.zip && ls jre$j-*.tar.xz || { echo "Java $j nao veio"; exit 1; }
done
