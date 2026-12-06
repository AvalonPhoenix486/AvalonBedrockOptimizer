#!/usr/bin/env python3
"""MODELO (nao e o PowerShell) do algoritmo de Write-JsonAtomic/Read-JsonFile com queda em cada passo.
Passos de Write-JsonAtomic quando o arquivo ja existe:
  0 tmp parcial | 1 tmp completo | 2 Replace: dest->bak | 3 Replace: tmp->dest | 4 hash conferido | 5 bak apagado
Uso: python tests/model_atomic_write.py   (sai com codigo 1 se algum caso falhar)
"""
import json, os, sys, tempfile, glob, uuid

OLD, NEW = {"v": "old"}, {"v": "new"}

def read_json(path):  # espelha Read-JsonFile
    src = path
    if not os.path.isfile(src):
        baks = glob.glob(path + ".bak_*")
        if not baks:
            return None
        src = max(baks, key=os.path.getmtime)
    try:
        return json.load(open(src, "rb"))
    except Exception:
        return None

def write_atomic(path, obj, crash_at=None, replace_fails=False):  # espelha Write-JsonAtomic
    tmp = path + ".new"
    data = json.dumps(obj).encode()
    if crash_at == 0:
        open(tmp, "wb").write(data[: len(data) // 2]); raise SystemExit("crash")
    open(tmp, "wb").write(data)
    if crash_at == 1: raise SystemExit("crash")
    if not os.path.exists(path):
        os.rename(tmp, path); return
    bak = path + ".bak_" + uuid.uuid4().hex[:8]
    while os.path.exists(bak): bak = path + ".bak_" + uuid.uuid4().hex[:8]
    os.rename(path, bak)                 # Replace, parte 1
    if crash_at == 2: raise SystemExit("crash")
    if replace_fails:                    # falha de Replace apos a 1a troca -> restaura o backup
        os.rename(bak, path); raise OSError("replace failed")
    os.rename(tmp, path)                 # Replace, parte 2
    if crash_at == 3: raise SystemExit("crash")
    assert open(path, "rb").read() == data
    if crash_at == 4: raise SystemExit("crash")
    os.remove(bak)

fails = []
def check(name, cond):
    print(("ok   " if cond else "FAIL ") + name)
    if not cond: fails.append(name)

for crash in (0, 1, 2, 3, 4, None):
    d = tempfile.mkdtemp(); p = os.path.join(d, "state.json")
    write_atomic(p, OLD)
    try: write_atomic(p, NEW, crash_at=crash)
    except SystemExit: pass
    got = read_json(p)
    if crash is None:
        check("sem queda: novo e sem residuo (.bak/.new)", got == NEW and os.listdir(d) == ["state.json"])
    else:
        check("queda no passo %s: leitura devolve JSON inteiro (antigo ou novo)" % crash, got in (OLD, NEW))
        if crash in (3, 4): check("queda no passo %s: bak preservado" % crash, bool(glob.glob(p + ".bak_*")))
    # regravacao apos queda funciona e le o novo valor
    write_atomic(p, {"v": "next"})
    check("regravacao apos queda (passo %s)" % crash, read_json(p) == {"v": "next"})

d = tempfile.mkdtemp(); p = os.path.join(d, "state.json"); write_atomic(p, OLD)
try: write_atomic(p, NEW, replace_fails=True)
except OSError: pass
check("falha do Replace: original preservado e legivel", read_json(p) == OLD)
d = tempfile.mkdtemp(); p = os.path.join(d, "state.json")
check("arquivo inexistente e sem bak -> None", read_json(p) is None)
write_atomic(p, OLD); check("primeira gravacao (Move)", read_json(p) == OLD and os.listdir(d) == ["state.json"])
sys.exit(1 if fails else 0)
