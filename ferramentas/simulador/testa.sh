#!/bin/bash
# Abre o app no Simulador da Apple, passa pelas telas e tenta rodar o jogo. Fotos e registros em fotos/
# uso: testa.sh <App.app> <versões do Minecraft...>
mkdir -p fotos; app=$1; shift
ios=; [[ "$1" = ios* ]] && { ios=${1#ios}; shift; }   # ios18.5 na frente das versoes: testa nesse iOS
id=io.github.ripspeedoflife.chaortic
codesign -f -s - "$app"/Frameworks/lwjgl34/*.dylib 2>&1 | tail -1   # dentro de pasta o --deep nao assina
codesign -f --deep -s - "$app" 2>&1 | tail -2
vtool -show-build "$app/AngelAuraAmethyst" | head -8
xcrun simctl list devices available > fotos/aparelhos.txt
if [ -n "$ios" ]; then
  if ! grep -q "^-- iOS $ios" fotos/aparelhos.txt; then   # nao vem no Mac: baixa da Apple
    x=$(ls -d /Applications/Xcode_16.*.app | sort -V | tail -1); sudo xcode-select -s "$x"; echo "baixando o iOS $ios com $x"
    xcodebuild -downloadPlatform iOS -buildVersion "$ios" 2>&1 | tail -4
    rt=$(xcrun simctl list runtimes | grep "iOS $ios" | grep -oE 'com.apple[^ ]*' | tail -1)
    [ -n "$rt" ] || { echo "nao deu para baixar o iOS $ios" | tee -a fotos/resultado.txt; xcrun simctl list runtimes; exit 1; }
    xcrun simctl create "iPad teste" "iPad (10th generation)" "$rt"; xcrun simctl create "iPhone teste" "iPhone 15" "$rt"
    xcrun simctl list devices available > fotos/aparelhos.txt
  fi
  awk -v v="-- iOS $ios" '/^--/{ok=index($0,v)==1} ok' fotos/aparelhos.txt > /tmp/ap.txt; mv /tmp/ap.txt fotos/aparelhos.txt
fi
grep -E "^--|iPhone|iPad" fotos/aparelhos.txt | head -30
falhas=""
vivo() { xcrun simctl spawn "$d" launchctl list | grep "$id" | grep -qE "^[0-9]"; }
liga() { # iPhone|iPad
  d=$(grep -E "^ +$1" fotos/aparelhos.txt | tail -1 | grep -oE '[0-9A-F-]{36}'); grep "$d" fotos/aparelhos.txt
  xcrun simctl boot "$d"; xcrun simctl bootstatus "$d" -b | tail -1
  xcrun simctl install "$d" "$app" || falhas="$falhas instalar-$1"
}
guarda() { # etiqueta
  xcrun simctl io "$d" screenshot "fotos/$1.png" 2>/dev/null
  dados=$(xcrun simctl get_app_container "$d" "$id" data)
  cp "$dados/Documents/latestlog.txt" "fotos/$1-log.txt"
}
abre() { # etiqueta lingua [aba]
  SIMCTL_CHILD_CHAORTIC_ABA=${3:-0} xcrun simctl launch "$d" "$id" -AppleLanguages "($2)" -AppleLocale "$2"
  sleep 20; guarda "$1"
  if vivo; then echo "$1: aberto"; else echo "$1: FECHOU"; falhas="$falhas $1"; tail -30 "fotos/$1-log.txt"; fi
  xcrun simctl terminate "$d" "$id"
}
toca() { echo "$1" > "$dados/Documents/t.tmp"; mv "$dados/Documents/t.tmp" "$dados/Documents/toque.txt"; sleep "${2:-4}"; }
preta() { # quase tudo preto? (os botoes por cima nao contam)
  sips -z 60 30 -s format bmp "$1" --out /tmp/foto.bmp > /dev/null 2>&1 && python3 - <<'P'
d = open("/tmp/foto.bmp", "rb").read(); i = int.from_bytes(d[10:14], "little"); n = int.from_bytes(d[28:30], "little") // 8
p = [d[k:k + 3] for k in range(i, len(d) - 3, n)]
from collections import Counter   # preta, ou lisa: so o ceu, sem chao nem barra de vida
raise SystemExit(0 if Counter(bytes(c >> 4 for c in x) for x in p).most_common(1)[0][1] > .7 * len(p) else 1)
P
}
coracoes() { # quantos coracoes vermelhos ha na barra de vida (10 num mundo novo)
  sips -s format bmp "$1" --out /tmp/vida.bmp > /dev/null 2>&1 && python3 - <<'P'
import struct
d = open("/tmp/vida.bmp", "rb").read(); i, = struct.unpack_from("<I", d, 10); w, h = struct.unpack_from("<ii", d, 18); n = d[28] // 8
linha = (w * n + 3) // 4 * 4; alto = h < 0; h = abs(h); melhor = 0
for y in range(int(h * .9), h):   # so o pe da tela
    o = i + (y if alto else h - 1 - y) * linha; grupos = 0; fora = 99; seguidos = 0
    for x in range(w // 4, w // 2):
        b, g, r = d[o + x * n:o + x * n + 3]
        if r > 230 and g < 50 and b < 50:
            seguidos += 1
            if seguidos == 4: grupos += 1
        else: seguidos = 0
    melhor = max(melhor, grupos)
print(melhor // 2)   # o coracao tem duas pontas em cima
P
}
mundo() { # nome da foto: Um jogador, Criar mundo (na lista e na tela de criar) e espera entrar
  sleep 10
  for i in $(seq 0 60); do
    # o jogo ignora toques enquanto a tela de carregamento some: se nada comecou, toca de novo
    if [ $((i % 12)) = 0 ] && ! grep -qiE "Starting integrated|Preparing (level|spawn|start)" "$l"; then
      toca "0 0.25 58"; toca "79 1 -42"
      xcrun simctl io "$d" screenshot "fotos/jogo-$1-criar.png" 2>/dev/null
      toca "-80 1 -18"
    fi
    if grep -qE "logged in with entity id|joined the game" "$l"; then
      sleep 25; xcrun simctl io "$d" screenshot "fotos/jogo-$1-mundo.png" 2>/dev/null
      # mais fotos: mostram se algo na tela pisca ou some
      for k in 2 3 4 5; do sleep 2; xcrun simctl io "$d" screenshot "fotos/jogo-$1-mundo$k.png" 2>/dev/null; done
      if vivo && ! grep -qE "$erros" "$l"; then
        preta "fotos/jogo-$1-mundo.png" && { echo "entrou no mundo, mas a tela esta VAZIA"; return; }
        local c="" ruim="" f; for f in "" 2 3 4 5; do f=$(coracoes "fotos/jogo-$1-mundo$f.png"); c="$c ${f:-0}"; [ "${f:-0}" -ge 9 ] || ruim=1; done   # o defeito vai e volta
        [ -z "$ruim" ] || { echo "entrou no mundo, mas a INTERFACE esta incompleta (coracoes:$c)"; return; }
        echo "entrou no mundo"; return
      fi
      echo "FECHOU no mundo"; return
    fi
    vivo && ! grep -qE "$erros" "$l" || { echo "FECHOU criando o mundo"; return; }
    sleep 4
  done
  echo "nao entrou no mundo"
}
parado() { # onde o jogo travou: pilhas do Java (vao para o registro) e do resto do app
  local p=$(xcrun simctl spawn "$d" launchctl list | grep "$id" | awk '{print $1}')
  sample "$p" 2 -file "fotos/jogo-$1-pilhas.txt" > /dev/null 2>&1
  kill -QUIT "$p"; sleep 4
  ps -Ao pid,pcpu,rss,comm | sort -k2 -nr | head -15 > "fotos/jogo-$1-programas.txt"
}
erros="^exit\\(.*called|Needs the account that owns|Game crashed!|^# A fatal error"
joga() { # versão[:motor gráfico]
  local n=${1//:/-}
  local zip="" im=SIMCTL_CHILD_V=1   # versao+importa: o jogo entra pelo Importar do computador, sem conta
  [[ "$1" = *+importa* ]] && { zip=/tmp/importa.zip; rm -f $zip; im=SIMCTL_CHILD_CHAORTIC_IMPORTA=$zip; }
  python3 "$(dirname "$0")/prepara_jogo.py" "$dados/Documents" "${1%%+*}" $zip || { falhas="$falhas baixar-$n"; return; }
  rm -f "$dados/Documents/latestlog.txt"   # senao le o registro da versao anterior
  local sem=SIMCTL_CHILD_X; [[ "$1" = *+rust ]] && sem=SIMCTL_CHILD_CHAORTIC_RUST   # versao+rust: com a peca em Rust
  # versao+gl: a LWJGL conta no registro quais funcoes graficas faltam
  local gl=SIMCTL_CHILD_Y=1; [[ "$1" = *+gl ]] && gl="SIMCTL_CHILD_JAVA_TOOL_OPTIONS=-Dorg.lwjgl.util.Debug=true"
  local tr=SIMCTL_CHILD_Z=1; [[ "$1" = *+traco* ]] && tr=SIMCTL_CHILD_CHAORTIC_TRACO=1   # versao+traco: cada desenho de um quadro
  # versao+m1 (como antes da 0.2.4: blocos como o jogo pediu, com acesso direto) ou +m3 (espera a GPU a cada quadro), para comparar
  local co=SIMCTL_CHILD_W=1; [[ "$1" =~ \+m([1-3]) ]] && co=SIMCTL_CHILD_CHAORTIC_COPIA=${BASH_REMATCH[1]}
  env "$gl" $tr $co $im $sem=1 SIMCTL_CHILD_CHAORTIC_JOGAR=1 xcrun simctl launch "$d" "$id"
  local r=demorou
  for i in $(seq 60); do
    sleep 4; l="$dados/Documents/latestlog.txt"
    if grep -qE "Sound engine started|Starting up SoundSystem" "$l"; then r=abriu; sleep 15; break; fi
    vivo || { r=FECHOU; break; }
    grep -qE "$erros" "$l" && { r="saiu com erro"; break; }
    [ $i = 8 ] && xcrun simctl io "$d" screenshot "fotos/jogo-$n-inicio.png" 2>/dev/null
  done
  [ "$r" = demorou ] && parado "$n"
  guarda "jogo-$n"; vivo || r=FECHOU
  if [ -n "$zip" ]; then
    grep "\[Import\]" "$l" | cut -c1-300; grep -E "MCDL.*Downloading" "$l" | head -12
    fora=$(cd "$dados/Documents/instances/default"; ls -d versions/fora ../versions saves/Mundo launcher_accounts.json mods/assets 2>/dev/null)
    [ -z "$fora" ] || { echo "IMPORTOU o que nao devia: $fora"; falhas="$falhas importa-demais"; }
  fi
  [ "$r" = abriu ] && { m=$(mundo "$n"); r="abriu, $m"; cp "$l" "fotos/jogo-$n-log.txt"; }
  cp "$dados"/Documents/instances/default/hs_err* "$dados"/Documents/instances/default/crash-reports/* fotos/ 2>/dev/null
  echo "jogo $1: $r" | tee -a fotos/resultado.txt "${GITHUB_STEP_SUMMARY:-/dev/null}"; [ "$r" = "abriu, entrou no mundo" ] || { falhas="$falhas jogo-$n"; tail -60 "fotos/jogo-$n-log.txt" | cut -c1-300; }
  xcrun simctl terminate "$d" "$id"
  # o motivo de a placa de video do simulador ter recusado algo so aparece no registro do Mac
  [[ "$r" = *FECHOU* ]] && { log show --last 6m --style compact --predicate 'process == "SimMetalHost" OR process == "MTLSimDriverHost"' 2>/dev/null | tail -80 > "fotos/jogo-$n-video.txt"; grep -iE "assert|fail|must|invalid" "fotos/jogo-$n-video.txt" | tail -8 | cut -c1-400; }
  # se a placa de video do simulador caiu junto, as versoes seguintes cairiam por causa dela
  [[ "$r" = abriu* ]] || { xcrun simctl shutdown "$d"; xcrun simctl boot "$d"; xcrun simctl bootstatus "$d" -b | tail -1; }
}
liga iPhone; abre iphone-pt pt-BR; abre iphone-en en-US
[ "$TELAS" = false ] || for a in 1 2 3 4; do abre "iphone-pt-aba$a" pt-BR $a; done
for v in "$@"; do joga "$v"; done
# sem o JIT e sem o StikDebug: o app tem de explicar o que falta
for l in en-US pt-BR; do
  # o preparo do jogo manda nao esperar o JIT; aqui tem de esperar
  plutil -replace debug.debug_skip_wait_jit -bool false "$dados/Documents/launcher_preferences_v2.plist"
  SIMCTL_CHILD_CHAORTIC_JOGAR=1 SIMCTL_CHILD_CHAORTIC_SEM_JIT=1 xcrun simctl launch "$d" "$id" -AppleLanguages "($l)" -AppleLocale "$l"; sleep 25; guarda sem-jit-$l
  vivo && echo "sem-jit-$l: aberto" | tee -a fotos/resultado.txt || echo "sem-jit-$l: FECHOU" | tee -a fotos/resultado.txt; xcrun simctl terminate "$d" "$id"
  # instalado com um certificado que nao deixa ligar o JIT: avisa e continua aberto
  SIMCTL_CHILD_CHAORTIC_JOGAR=1 SIMCTL_CHILD_CHAORTIC_ASSINATURA=1 xcrun simctl launch "$d" "$id" -AppleLanguages "($l)" -AppleLocale "$l"; sleep 15; guarda assinatura-$l
  vivo && echo "assinatura-$l: aberto" | tee -a fotos/resultado.txt || { echo "assinatura-$l: FECHOU" | tee -a fotos/resultado.txt; falhas="$falhas assinatura-$l"; }; xcrun simctl terminate "$d" "$id"
done
xcrun simctl shutdown "$d"
[ "$TELAS" = false ] || { liga iPad; abre ipad-es es; abre ipad-es-aba1 es 1; abre ipad-es-aba4 es 4; }
cp ~/Library/Logs/DiagnosticReports/*{AngelAura,Metal}* /Library/Logs/DiagnosticReports/*Metal* fotos/ 2>/dev/null
echo "FALHAS:${falhas:- nenhuma}"; [ -z "$falhas" ]
