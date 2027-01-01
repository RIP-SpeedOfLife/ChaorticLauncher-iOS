#!/bin/bash
# Abre o app no Simulador da Apple e guarda fotos e registros em fotos/
mkdir -p fotos
app=artifacts/Payload/AngelAuraAmethyst.app
id=io.github.ripspeedoflife.chaortic
codesign -f --deep -s - "$app" 2>&1 | tail -2
file "$app/AngelAuraAmethyst"; vtool -show-build "$app/AngelAuraAmethyst" | head
xcrun simctl list devices available | tee fotos/aparelhos.txt | head -30
ok=1
testa() { # nome-do-aparelho etiqueta lingua
  local d; d=$(xcrun simctl list devices available | grep -m1 -F "$1 (" | grep -oE '[0-9A-F-]{36}')
  [ -n "$d" ] || { echo "sem $1"; return; }
  xcrun simctl boot "$d"; xcrun simctl bootstatus "$d" -b >/dev/null
  xcrun simctl install "$d" "$app" || { ok=0; return; }
  xcrun simctl launch "$d" "$id" -AppleLanguages "($3)" -AppleLocale "$3" || ok=0
  sleep 25
  xcrun simctl io "$d" screenshot "fotos/$2.png"
  local dados; dados=$(xcrun simctl get_app_container "$d" "$id" data)
  cp "$dados/Documents/latestlog.txt" "fotos/$2-log.txt"; tail -40 "fotos/$2-log.txt"
  xcrun simctl spawn "$d" launchctl list | grep -q "$id" && echo "$2: aberto" || { echo "$2: FECHOU"; ok=0; }
  cp ~/Library/Logs/DiagnosticReports/AngelAura* fotos/ 2>/dev/null
  xcrun simctl shutdown "$d"
}
primeiro() { xcrun simctl list devices available | grep -E "^ +$1" | head -1 | sed -E 's/^ +(.*) \([0-9A-F-]{36}\).*/\1/'; }
testa "$(primeiro iPhone)" iphone-pt pt-BR
testa "$(primeiro iPad)" ipad-es es
[ $ok = 1 ]
