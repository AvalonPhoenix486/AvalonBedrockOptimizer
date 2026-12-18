#!/usr/bin/env python3
"""Gera e verifica pacotes de atualizacao lidos por scripts/Apply-Update.ps1 (somente stdlib).

  python tools/make_update.py build --src <pasta> --out <zip> --id <id> [--kind normal|infrastructure]
                                    [--desc TXT] [--requires N.N.N] [--new-version N.N.N]
  python tools/make_update.py verify <zip> [--allow-infrastructure] [--current-version N.N.N]

<pasta> reproduz o layout do projeto (ex.: <pasta>/docs/TASKS.md).
verify ESPELHA as verificacoes de Apply-Update.ps1 / Common.ps1 (mesma ordem de rejeicao). E um MODELO das regras, nao
o script: a prova no Windows e a suite tests/Test-Infrastructure.ps1. Mantenha as duas versoes iguais (DECISIONS D-011).
"""
import argparse, hashlib, json, os, re, sys, time, zipfile

MANIFEST = "UPDATE_MANIFEST.json"
MAX_ENTRIES, MAX_TOTAL, MAX_ZIP, MAX_MANIFEST = 2000, 209715200, 104857600, 262144
NORMAL_ROOTS = ("docs/", "src/", "tests/", "tools/", "reports/sandbox/")
NORMAL_FILES = ("readme.md", "version")
INFRA_FILES = ("setup.cmd", ".gitignore", ".gitattributes")
EXEC_EXT = (".ps1", ".psm1", ".psd1", ".bat", ".cmd", ".exe", ".dll", ".com", ".scr", ".vbs", ".vbe", ".wsf",
            ".msi", ".lnk", ".reg", ".jar", ".hta")
RESERVED = re.compile(r"^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$")
ALLOWED_TOP = ("schema_version", "update_id", "kind", "description", "requires_version", "new_version", "files")


def safe_path_problem(p, allow_git=False):
    """Espelho de Test-SafeRelativePath. None se seguro."""
    if not p.strip():
        return "caminho vazio"
    if re.search(r"[\x00-\x1f]", p):
        return "caracteres de controle"
    if len(p) > 240:
        return "caminho longo demais"
    q = p.replace("\\", "/")
    if q.startswith("/"):
        return "caminho absoluto"
    if ":" in q:
        return "dois-pontos (unidade ou fluxo alternativo) nao permitido"
    if re.search(r'[<>"|?*]', q):
        return "caracteres invalidos"
    if q.endswith("/"):
        return "entrada de diretorio"
    for seg in q.split("/"):
        if seg == "":
            return "segmento vazio"
        if seg in (".", ".."):
            return "segmento relativo (. ou ..)"
        if seg.endswith(".") or seg.endswith(" "):
            return "segmento termina com ponto ou espaco"
        if re.search(r"~\d", seg):
            return "nome curto 8.3 (~N) nao permitido"
        if RESERVED.match(seg.split(".")[0].upper()):
            return "nome reservado do Windows"
        if not allow_git and seg.lower() == ".git":
            return "acesso a .git nao permitido"
    return None


def update_class(p):
    """Espelho de Get-UpdatePathClass: 'normal', 'infra' ou None."""
    n = p.lower()
    if n.startswith(NORMAL_ROOTS) or n in NORMAL_FILES:
        return "normal"
    if n.startswith("scripts/") or n in INFRA_FILES:
        return "infra"
    return None


def is_exec(p):
    return os.path.splitext(p)[1].lower() in EXEC_EXT


def link_problem(info):
    """Espelho de Test-ZipEntryLink (atributos externos do ZIP)."""
    ea = info.external_attr
    if ((ea >> 16) & 0xF000) == 0xA000:
        return "marcada como link simbolico (modo Unix)"
    if ea & 0x400:
        return "marcada como ponto de reanalise do Windows"
    return None


def collisions(paths):
    """Espelho de Test-PathCollisions (sem diferenciar maiusculas)."""
    probs, seen = [], {}
    for p in paths:
        k = p.lower()
        if k in seen:
            probs.append("entrada duplicada: " + p)
        else:
            seen[k] = p
    for k, p in list(seen.items()):
        segs = p.split("/")
        for i in range(1, len(segs)):
            if "/".join(segs[:i]).lower() in seen:
                probs.append("colisao arquivo/pasta: " + "/".join(segs[:i]))
    return probs


def sha(data):
    return hashlib.sha256(data).hexdigest()


def _is_int(v):
    return isinstance(v, int) and not isinstance(v, bool)


def verify(zpath, allow_infra=False, current_version=None):
    """Lista com o primeiro problema (Apply-Update.ps1 para na primeira rejeicao). Vazia = aceitaria."""
    def fail(msg):
        return [msg]
    if os.path.getsize(zpath) == 0:
        return fail("ZIP vazio.")
    if os.path.getsize(zpath) > MAX_ZIP:
        return fail("ZIP maior que o limite de 100 MB.")
    try:
        z = zipfile.ZipFile(zpath)
    except zipfile.BadZipFile as e:
        return fail("Nao foi possivel abrir o ZIP: %s" % e)
    with z:
        infos = z.infolist()
        manifest = None
        names, by_name, total = [], {}, 0
        for n_ent, i in enumerate(infos, 1):
            if n_ent > MAX_ENTRIES:
                return fail("ZIP com entradas demais")
            name = i.filename
            if "\\" in name:
                return fail("Entrada com barra invertida rejeitada: %r" % name)
            if name.endswith("/"):
                if i.file_size != 0:
                    return fail("Entrada de diretorio com conteudo: " + name)
                continue
            lk = link_problem(i)
            if lk:
                return fail("Entrada rejeitada %r: %s" % (name, lk))
            if name.lower() == MANIFEST.lower():
                if name != MANIFEST:
                    return fail("Nome do manifesto com maiusculas/minusculas incorretas: %r" % name)
                if manifest is not None:
                    return fail("Manifesto duplicado no ZIP: " + MANIFEST)
                manifest = i
                continue
            r = safe_path_problem(name)
            if r:
                return fail("Entrada rejeitada %r: %s" % (name, r))
            if update_class(name) is None:
                return fail("Entrada rejeitada %r: caminho fora da lista permitida" % name)
            total += i.file_size
            if total > MAX_TOTAL:
                return fail("Conteudo descompactado maior que o limite de 200 MB.")
            names.append(name)
            by_name.setdefault(name, i)
        if manifest is None:
            return fail("ZIP sem " + MANIFEST)
        if not names:
            return fail("ZIP sem arquivos para aplicar.")
        c = collisions(names)
        if c:
            return fail("ZIP rejeitado: " + "; ".join(c))
        if manifest.file_size > MAX_MANIFEST:
            return fail("Manifesto maior que o limite de %d bytes." % MAX_MANIFEST)
        raw = z.read(manifest)
        if len(raw) > MAX_MANIFEST:
            return fail("Manifesto maior que o limite (conteudo real).")
        try:
            text = raw.decode("utf-8").lstrip("﻿")
            m = json.loads(text)
        except Exception as e:  # noqa: BLE001
            return fail("Manifesto de atualizacao invalido (JSON): %s" % e)
        if not isinstance(m, dict):
            return fail("Manifesto: a raiz deve ser um objeto JSON.")
        for k in m:
            if k not in ALLOWED_TOP:
                return fail("Manifesto: campo desconhecido %r." % k)
        for k in ALLOWED_TOP:
            if len(re.findall('"' + k + r'"\s*:', text)) > 1:
                return fail("Manifesto: chave duplicada %r." % k)
        if "schema_version" not in m:
            return fail("Manifesto: campo schema_version ausente.")
        if not _is_int(m["schema_version"]) or m["schema_version"] != 1:
            return fail("Manifesto: schema_version deve ser o numero 1.")
        if "update_id" not in m:
            return fail("Manifesto: campo update_id ausente.")
        if not isinstance(m["update_id"], str) or not re.fullmatch(r"[A-Za-z0-9._-]{1,64}", m["update_id"]):
            return fail("Manifesto: update_id invalido.")
        kind = "normal"
        if "kind" in m:
            if not isinstance(m["kind"], str) or m["kind"] not in ("normal", "infrastructure"):
                return fail('Manifesto: kind deve ser "normal" ou "infrastructure".')
            kind = m["kind"]
        if "description" in m and (not isinstance(m["description"], str) or len(m["description"]) > 500):
            return fail("Manifesto: description invalida.")
        for vk in ("requires_version", "new_version"):
            if vk in m and (not isinstance(m[vk], str) or not re.fullmatch(r"\d+\.\d+\.\d+", m[vk])):
                return fail("Manifesto: %s deve ser texto no formato N.N.N." % vk)
        if "files" not in m:
            return fail("Manifesto: campo files ausente.")
        if not isinstance(m["files"], list) or not m["files"] or len(m["files"]) > MAX_ENTRIES:
            return fail("Manifesto: files deve ser uma lista nao vazia.")
        if kind == "infrastructure" and not allow_infra:
            return fail("Atualizacao de INFRAESTRUTURA sem -AllowInfrastructure.")
        if "requires_version" in m and current_version is not None and m["requires_version"] != current_version:
            return fail("Esta atualizacao exige a versao %s, mas o projeto esta na %s." % (m["requires_version"], current_version))
        expected = {}
        for mf in m["files"]:
            if not isinstance(mf, dict):
                return fail("Manifesto: cada item de files deve ser um objeto.")
            if sorted(mf.keys()) != ["path", "sha256"]:
                return fail("Manifesto: cada item de files deve ter somente path e sha256.")
            if not isinstance(mf["path"], str) or not isinstance(mf["sha256"], str):
                return fail("Manifesto: path e sha256 devem ser texto.")
            mp = mf["path"]
            if "\\" in mp:
                return fail("Manifesto: caminho com barra invertida %r." % mp)
            r = safe_path_problem(mp)
            if r:
                return fail("Manifesto: caminho rejeitado %r: %s" % (mp, r))
            if not re.fullmatch(r"[0-9a-f]{64}", mf["sha256"]):
                return fail("Manifesto: sha256 invalido para %r." % mp)
            if mp in expected:
                return fail("Manifesto: caminho duplicado " + mp)
            expected[mp] = mf["sha256"]
        for n in names:
            if n not in expected:
                return fail("Arquivo no ZIP nao listado no manifesto: %r" % n)
        for n in expected:
            if n not in by_name:
                return fail("Arquivo listado no manifesto ausente do ZIP: %r" % n)
        if kind != "infrastructure":
            for n in names:
                if update_class(n) == "infra":
                    return fail("%r e arquivo central da infraestrutura (use kind=infrastructure)." % n)
                if is_exec(n):
                    return fail("%r e script/executavel: so em atualizacoes de infraestrutura." % n)
        for n in sorted(names):
            data = z.read(by_name[n])
            if len(data) > by_name[n].file_size:
                return fail("conteudo real maior que o declarado: " + n)
            if sha(data) != expected[n]:
                return fail("SHA-256 diverge do manifesto em %s" % n)
        if kind == "infrastructure":
            for n in names:
                if is_exec(n):
                    if os.path.splitext(n)[1].lower() not in (".ps1", ".cmd"):
                        return fail("Tipo de arquivo executavel nao suportado: %r" % n)
                    if any(b > 127 for b in z.read(by_name[n])):
                        return fail("%s: contem bytes nao-ASCII" % n)
    return []


def build(src, out, uid, desc, requires, new_version, kind):
    files = []
    for dp, _, fns in os.walk(src):
        for fn in fns:
            full = os.path.join(dp, fn)
            files.append((os.path.relpath(full, src).replace(os.sep, "/"), full))
    files.sort()
    if not files:
        sys.exit("nenhum arquivo em --src")
    manifest = {"schema_version": 1, "update_id": uid, "kind": kind, "description": desc, "files": []}
    if requires:
        manifest["requires_version"] = requires
    if new_version:
        manifest["new_version"] = new_version
    with zipfile.ZipFile(out, "x", zipfile.ZIP_DEFLATED) as z:
        for rel, full in files:
            data = open(full, "rb").read()
            manifest["files"].append({"path": rel, "sha256": sha(data)})
            t = max(time.localtime(os.path.getmtime(full))[:6], (1980, 1, 1, 0, 0, 0))
            z.writestr(zipfile.ZipInfo(rel, t), data, zipfile.ZIP_DEFLATED)
        z.writestr(MANIFEST, json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
    probs = verify(out, allow_infra=(kind == "infrastructure"))
    if probs:
        os.remove(out)
        sys.exit("pacote gerado seria REJEITADO: " + probs[0])
    print(f"{out}: {len(files)} arquivos, kind={kind}, sha256 {sha(open(out, 'rb').read())}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    sp = ap.add_subparsers(dest="cmd", required=True)
    b = sp.add_parser("build")
    b.add_argument("--src", required=True)
    b.add_argument("--out", required=True)
    b.add_argument("--id", required=True)
    b.add_argument("--kind", default="normal", choices=["normal", "infrastructure"])
    b.add_argument("--desc", default="")
    b.add_argument("--requires")
    b.add_argument("--new-version")
    v = sp.add_parser("verify")
    v.add_argument("zip")
    v.add_argument("--allow-infrastructure", action="store_true")
    v.add_argument("--current-version")
    a = ap.parse_args()
    if a.cmd == "build":
        build(a.src, a.out, a.id, a.desc, a.requires, a.new_version, a.kind)
    else:
        p = verify(a.zip, a.allow_infrastructure, a.current_version)
        print("\n".join(p) if p else "OK")
        sys.exit(1 if p else 0)
