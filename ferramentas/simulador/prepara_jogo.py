"""Prepara uma versão do Minecraft no app instalado no simulador (só para o teste automático).
uso: prepara_jogo.py <Documents do app> <versão>"""
import hashlib, json, os, plistlib, re, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor

casa, versao = sys.argv[1:3]
jogo = os.path.join(casa, "instances/default")

def baixa(url, destino, sha=None):
    if os.path.exists(destino): return destino
    os.makedirs(os.path.dirname(destino), exist_ok=True)
    for vez in range(4):
        try:
            dados = urllib.request.urlopen(url, timeout=60).read()
            if sha and hashlib.sha1(dados).hexdigest() != sha: raise OSError("sha1 " + url)
            open(destino, "wb").write(dados); return destino
        except OSError:
            if vez == 3: raise

lista = json.load(urllib.request.urlopen("https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"))
if versao == "latest": versao = lista["latest"]["release"]
item = next(v for v in lista["versions"] if v["id"] == versao)
pasta = f"{jogo}/versions/{versao}/{versao}"
v = json.load(open(baixa(item["url"], pasta + ".json"), encoding="utf8"))
fila = [(v["downloads"]["client"]["url"], pasta + ".jar", v["downloads"]["client"]["sha1"])]
for lib in v["libraries"]:
    a = lib["downloads"].get("artifact")
    if not a or lib["name"].startswith("org.lwjgl") or "natives" in lib: continue
    if lib["name"].startswith("net.java.dev.jna:jna:") and tuple(map(int, re.findall(r"\d+", lib["name"].split(":")[2])[:3])) <= (5, 13, 0):
        a = {"url": "https://repo1.maven.org/maven2/net/java/dev/jna/jna/5.13.0/jna-5.13.0.jar",
             "path": "net/java/dev/jna/jna/5.13.0/jna-5.13.0.jar", "sha1": "1200e7ebeedbe0d10062093f32925a912020e747"}
    fila.append((a["url"], f"{jogo}/libraries/{a['path']}", a["sha1"]))
indice = json.load(open(baixa(v["assetIndex"]["url"], f"{jogo}/assets/indexes/{v['assetIndex']['id']}.json"), encoding="utf8"))
for o in indice["objects"].values():
    h = o["hash"]; fila.append((f"https://resources.download.minecraft.net/{h[:2]}/{h}", f"{jogo}/assets/objects/{h[:2]}/{h}", h))
with ThreadPoolExecutor(48) as p: list(p.map(lambda f: baixa(*f), fila))

json.dump({"username": "Teste", "profileId": "00000000-0000-0000-0000-000000000000"}, open(casa + "/accounts/Teste.json", "w"))
json.dump({"profiles": {"Teste": {"name": "Teste", "lastVersionId": versao}}, "selectedProfile": "Teste"},
          open(jogo + "/launcher_profiles.json", "w"))
arq = casa + "/launcher_preferences_v2.plist"
pref = plistlib.load(open(arq, "rb"))
pref["internal"]["selected_account"] = "Teste"
pref["debug"]["debug_skip_wait_jit"] = True
for k in pref["warnings"]: pref["warnings"][k] = False
plistlib.dump(pref, open(arq, "wb"))
print(versao, "Java", v.get("javaVersion", {}).get("majorVersion"), len(fila), "arquivos")
