"""Prepara uma versão do Minecraft no app instalado no simulador (só para o teste automático).
uso: prepara_jogo.py <Documents do app> <versão>[:motor gráfico] [arquivo.zip]
Com o .zip, o jogo não vai para o app: vira o .zip que uma pessoa faria no Windows, para testar o Importar do computador."""
import hashlib, json, os, plistlib, re, shutil, subprocess, sys, time, urllib.request, zipfile
from concurrent.futures import ThreadPoolExecutor

casa = sys.argv[1]
versao, _, motor = sys.argv[2].partition(":")
real = jogo = os.path.join(casa, "instances/default")
pacote = sys.argv[3] if len(sys.argv) > 3 else None
if pacote:
    jogo = "/tmp/importa/.minecraft"
    for p in [jogo] + [f"{real}/{n}" for n in ("versions", "libraries", "assets")]: shutil.rmtree(p, ignore_errors=True)

def no_windows(lib):   # o launcher oficial do Windows so baixa o que serve para ele
    vale = not lib.get("rules")
    for r in lib.get("rules", []):
        if r.get("os", {}).get("name", "windows") == "windows": vale = r["action"] == "allow"
    return vale

def baixa(url, destino, sha=None):
    if os.path.exists(destino): return destino
    os.makedirs(os.path.dirname(destino), exist_ok=True)
    for vez in range(8):
        try:
            dados = urllib.request.urlopen(url, timeout=60).read()
            if sha and hashlib.sha1(dados).hexdigest() != sha: raise OSError("sha1 " + url)
            open(destino, "wb").write(dados); return destino
        except OSError:
            if vez == 7: raise
            time.sleep(1 + vez)

lista = json.load(urllib.request.urlopen("https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"))
if versao == "latest": versao = lista["latest"]["release"]
item = next(v for v in lista["versions"] if v["id"] == versao)
pasta = f"{jogo}/versions/{versao}/{versao}"
v = json.load(open(baixa(item["url"], pasta + ".json"), encoding="utf8"))
fila = [(v["downloads"]["client"]["url"], pasta + ".jar", v["downloads"]["client"]["sha1"])]
for lib in v["libraries"]:
    if pacote and not no_windows(lib): continue
    a = lib["downloads"].get("artifact")
    lwjgl = lib["name"].startswith("org.lwjgl")
    # da 3.4 em diante parte da LWJGL vem do jogo (MinecraftResourceUtils.m)
    if lwjgl and (lib["name"].count(":") > 2 or not re.match(r"[^:]+:[^:]+:3\.[4-9]", lib["name"])): continue
    if not a or "natives" in lib: continue
    if lib["name"].startswith("net.java.dev.jna:jna:") and tuple(map(int, re.findall(r"\d+", lib["name"].split(":")[2])[:3])) <= (5, 13, 0):
        a = {"url": "https://repo1.maven.org/maven2/net/java/dev/jna/jna/5.13.0/jna-5.13.0.jar",
             "path": "net/java/dev/jna/jna/5.13.0/jna-5.13.0.jar", "sha1": "1200e7ebeedbe0d10062093f32925a912020e747"}
    fila.append((a["url"], f"{jogo}/libraries/{a['path']}", a["sha1"]))
indice = json.load(open(baixa(v["assetIndex"]["url"], f"{jogo}/assets/indexes/{v['assetIndex']['id']}.json"), encoding="utf8"))
for o in indice["objects"].values():
    h = o["hash"]; fila.append((f"https://resources.download.minecraft.net/{h[:2]}/{h}", f"{jogo}/assets/objects/{h[:2]}/{h}", h))
with ThreadPoolExecutor(16) as p: list(p.map(lambda f: baixa(*f), fila))

# O app troca a plataforma da biblioteca do JNA quando ela carrega. No iPhone ele contorna a assinatura;
# o Mac do simulador não deixa, então aqui ela já vai trocada e assinada.
for _, jar, _ in fila:
    if "/net/java/dev/jna/jna/" not in jar: continue
    nome = "com/sun/jna/darwin-aarch64/libjnidispatch.jnilib"
    with zipfile.ZipFile(jar) as z: partes = {n: z.read(n) for n in z.namelist()}
    lib = "/tmp/jnidispatch.dylib"
    open(lib, "wb").write(partes[nome])
    roda = lambda *c: subprocess.run(c, check=True, capture_output=True, text=True).stdout
    for dep in set(re.findall(r"^\s+(/System\S+/Versions/\w+/\S+)", roda("otool", "-L", lib), re.M)):
        roda("install_name_tool", "-change", dep, re.sub(r"/Versions/\w+", "", dep), lib)
    roda("vtool", "-set-build-version", "7", "14.0", "17.0", "-replace", "-output", lib, lib)
    roda("codesign", "-f", "-s", "-", lib)
    partes[nome] = open(lib, "rb").read()
    with zipfile.ZipFile(jar, "w", zipfile.ZIP_DEFLATED) as z:
        for n, d in partes.items(): z.writestr(n, d)

if pacote:
    # no computador a lista dos assets pode ser mais antiga que a da Mojang: o SHA1 nao bate, mas os arquivos sim
    i = f"{jogo}/assets/indexes/{v['assetIndex']['id']}.json"
    texto = json.load(open(i)); json.dump(texto, open(i, "w"), indent=1)
    for n in ("saves/Mundo/level.dat", "launcher_accounts.json", "mods/assets/objects/ab/mod.jar"):   # nada disso pode entrar
        os.makedirs(os.path.dirname(f"{jogo}/{n}"), exist_ok=True); open(f"{jogo}/{n}", "w").write("x")
    with zipfile.ZipFile(pacote, "w") as z:
        for raiz, _, nomes in os.walk(jogo):
            for n in nomes: z.write(os.path.join(raiz, n), os.path.relpath(os.path.join(raiz, n), os.path.dirname(jogo)))
        z.writestr("../versions/fora/fora.json", "{}")
    jogo = real

# so existe no simulador do teste: cada versao comeca sem mundos
shutil.rmtree(jogo + "/saves", ignore_errors=True)
json.dump({"username": "Teste", "profileId": "00000000-0000-0000-0000-000000000000"}, open(casa + "/accounts/Teste.json", "w"))
json.dump({"profiles": {"Teste": {"name": "Teste", "lastVersionId": versao}}, "selectedProfile": "Teste"},
          open(jogo + "/launcher_profiles.json", "w"))
arq = casa + "/launcher_preferences_v2.plist"
pref = plistlib.load(open(arq, "rb"))
pref["internal"]["selected_account"] = "Teste"
pref["debug"]["debug_skip_wait_jit"] = True
pref["general"]["check_sha"] = bool(pacote)   # no importar tem de ser como no aparelho
pref["general"]["debug_logging"] = True
pref["video"]["renderer"] = motor or "auto"
pref["control"]["hardware_hide"] = pref["control"]["recording_hide"] = False  # os botoes tem de sair nas fotos
for k in pref["warnings"]: pref["warnings"][k] = False
plistlib.dump(pref, open(arq, "wb"))
print(versao, "Java", v.get("javaVersion", {}).get("majorVersion"), len(fila), "arquivos")
