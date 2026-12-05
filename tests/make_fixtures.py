#!/usr/bin/env python3
"""Gera tests/fixtures/*.zip e confere, com o ESPELHO Python das regras, que cada um e aceito/rejeitado como esperado.

  update_*.zip   -> para Apply-Update.ps1   (regras espelhadas em tools/make_update.py: verify)
  restore_*.zip  -> para Restore.ps1        (regras espelhadas em verify_backup abaixo)

Isto prova o MODELO das regras no sandbox (Linux). O comportamento real dos scripts so e provado no Windows por
tests/Test-Infrastructure.ps1. Uso: python tests/make_fixtures.py   (sai com 1 se algum fixture divergir do esperado)
"""
import glob, hashlib, json, os, sys, warnings, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import make_update as mu  # noqa: E402

OUT = os.path.join(HERE, "fixtures")
DATE = (2026, 1, 1, 0, 0, 0)
VERSION = open(os.path.join(ROOT, "VERSION"), encoding="ascii").read().strip()
BODY = b"Arquivo de teste do Apply-Update. Pode ser apagado manualmente.\n"
SYMLINK_ATTR = (0o120777 << 16)
MANIFEST = mu.MANIFEST
BKP_MANIFEST = ".backup-manifest.sha256"


def sha(b):
    return hashlib.sha256(b).hexdigest()


def zi(name, attr=0):
    i = zipfile.ZipInfo(name, date_time=DATE)
    i.compress_type = zipfile.ZIP_DEFLATED
    i.external_attr = attr
    return i


def write_zip(name, items):
    """items: lista de (nome|ZipInfo, bytes)."""
    p = os.path.join(OUT, name)
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")  # nomes duplicados sao propositais
        with zipfile.ZipFile(p, "w", zipfile.ZIP_DEFLATED) as z:
            for n, d in items:
                z.writestr(n if isinstance(n, zipfile.ZipInfo) else zi(n), d)
    return p


def upd(name, entries, *, kind="normal", requires=None, files=None, mtext=None, mcopies=1, over=None):
    """Monta um ZIP de atualizacao. entries: [(nome_no_zip, bytes)]. files: itens do manifesto (padrao: derivados)."""
    if files is None:
        files = [{"path": n if isinstance(n, str) else n.filename, "sha256": sha(d)} for n, d in entries]
    m = {"schema_version": 1, "update_id": name[:-4].replace("_", "-"), "kind": kind,
         "description": "fixture de teste", "requires_version": requires or VERSION, "files": files}
    if over:
        m.update(over)
    text = mtext if mtext is not None else json.dumps(m, indent=2)
    items = list(entries) + [(MANIFEST, text.encode("utf-8"))] * mcopies
    write_zip(name, items)


def bkp(name, entries, *, manifest=None, mcopies=1):
    """Monta um ZIP no formato de backup (manifesto interno .backup-manifest.sha256)."""
    if manifest is None:
        manifest = "".join("%s  %s\n" % (sha(d), n if isinstance(n, str) else n.filename) for n, d in entries)
    write_zip(name, list(entries) + [(BKP_MANIFEST, manifest.encode())] * mcopies)


def verify_backup(zpath):
    """Espelho de Restore.ps1 (validacao estrutural + hash ao extrair). Lista de problemas; vazia = aceitaria."""
    with zipfile.ZipFile(zpath) as z:
        infos = z.infolist()
        mans = [i for i in infos if i.filename.lower() == BKP_MANIFEST]
        if not mans:
            return ["manifesto interno ausente"]
        if len(mans) > 1:
            return ["manifesto interno duplicado"]
        man = {}
        for line in z.read(mans[0]).decode().split("\n"):
            if not line:
                continue
            h, _, n = line.partition("  ")
            if len(h) != 64 or not n:
                return ["linha invalida no manifesto interno"]
            if n in man:
                return ["entrada duplicada no manifesto interno: " + n]
            man[n] = h
        names, by = [], {}
        for i in infos:
            n = i.filename
            if n.lower() == BKP_MANIFEST:
                continue
            if n.endswith("/"):
                return ["entrada de diretorio inesperada: " + n]
            if "\\" in n:
                return ["barra invertida: " + n]
            lk = mu.link_problem(i)
            if lk:
                return ["%s: %s" % (n, lk)]
            r = mu.safe_path_problem(n, allow_git=True)
            if r:
                return ["%s: %s" % (n, r)]
            names.append(n)
            by.setdefault(n, i)
        if not names:
            return ["ZIP sem arquivos"]
        c = mu.collisions(names)
        if c:
            return c[:1]
        for n in names:
            if n not in man:
                return ["fora do manifesto interno: " + n]
        for n in man:
            if n not in by:
                return ["ausente no ZIP: " + n]
        for n in names:
            if sha(z.read(by[n])) != man[n]:
                return ["SHA-256 diverge ao extrair: " + n]
    return []


def main():
    os.makedirs(OUT, exist_ok=True)
    for old in glob.glob(os.path.join(OUT, "*.zip")):
        os.remove(old)
    tasks = open(os.path.join(ROOT, "docs", "TASKS.md"), "rb").read()
    tasks_new = tasks.rstrip(b"\n") + b"\n- (fixture update_ok_multi) linha de teste, pode ser descartada.\n"
    infra_ps1 = b"# Script de teste da atualizacao de infraestrutura (nao faz nada).\r\n"
    cases = []  # (nome, allow_infra, deve_passar, tipo)

    # ---------- Atualizacoes VALIDAS ----------
    upd("update_ok.zip", [("tests/UPDATE_TEST.txt", BODY)])
    cases.append(("update_ok.zip", False, True, "u"))
    upd("update_ok_multi.zip", [("docs/TASKS.md", tasks_new), ("tests/UPDATE_TEST_2.txt", BODY),
                                ("src/novo/fundo/UPDATE_TEST_3.txt", BODY)])
    cases.append(("update_ok_multi.zip", False, True, "u"))
    upd("update_breaks_validate.zip", [("docs/PROJECT_STATE.md", b"# estado vazio de proposito\n"),
                                       ("tests/UPDATE_TEST_BREAK.txt", BODY)])
    cases.append(("update_breaks_validate.zip", False, True, "u"))  # estruturalmente valido; falha so na Validate.ps1
    upd("update_infra_ok.zip", [("scripts/_infra_test.ps1", infra_ps1)], kind="infrastructure")
    cases.append(("update_infra_ok.zip", True, True, "u"))

    # ---------- Atualizacoes INVALIDAS (todas devem ser rejeitadas, sem alterar o projeto) ----------
    h = sha(BODY)
    upd("update_bad_traversal.zip", [("../evil.txt", BODY)])
    upd("update_bad_absolute.zip", [("C:/Temp/evil.txt", BODY)])
    upd("update_bad_git.zip", [(".git/config", BODY)])
    upd("update_bad_hash.zip", [("tests/UPDATE_TEST.txt", BODY)], files=[{"path": "tests/UPDATE_TEST.txt", "sha256": "0" * 64}])
    upd("update_bad_unlisted.zip", [("tests/UPDATE_TEST.txt", BODY), ("src/extra.txt", BODY)],
        files=[{"path": "tests/UPDATE_TEST.txt", "sha256": h}])
    upd("update_bad_protected_report.zip", [("reports/TEST_RESULTS.json", b"{}")])
    upd("update_bad_protected_script.zip", [("scripts/Backup.ps1", b"# substituicao maliciosa\r\n")])   # kind normal
    upd("update_bad_protected_setup.zip", [("Setup.cmd", b"@echo off\r\n")])                              # kind normal
    upd("update_bad_exec_in_normal.zip", [("tests/run.ps1", b"# executavel em atualizacao comum\r\n")])
    upd("update_bad_duplicate_entries.zip", [("tests/UPDATE_TEST.txt", BODY), ("tests/UPDATE_TEST.txt", BODY + b"x")],
        files=[{"path": "tests/UPDATE_TEST.txt", "sha256": h}])
    upd("update_bad_duplicate_case.zip", [("tests/Update_Test.txt", BODY), ("tests/update_test.txt", BODY)])
    upd("update_bad_collision.zip", [("tests/x", BODY), ("tests/x/y.txt", BODY)])
    upd("update_bad_manifest_duplicate.zip", [("tests/UPDATE_TEST.txt", BODY)], mcopies=2)
    upd("update_bad_manifest_huge.zip", [("tests/UPDATE_TEST.txt", BODY)], over={"description": "A" * 300000})
    upd("update_bad_manifest_unknown_field.zip", [("tests/UPDATE_TEST.txt", BODY)], over={"exec": "calc.exe"})
    upd("update_bad_manifest_types.zip", [("tests/UPDATE_TEST.txt", BODY)], over={"schema_version": "1"})
    upd("update_bad_manifest_files_not_list.zip", [("tests/UPDATE_TEST.txt", BODY)], over={"files": "tests/UPDATE_TEST.txt"})
    upd("update_bad_manifest_dupkey.zip", [("tests/UPDATE_TEST.txt", BODY)],
        mtext='{"schema_version":1,"update_id":"dupkey","update_id":"outro","files":[{"path":"tests/UPDATE_TEST.txt","sha256":"%s"}]}' % h)
    upd("update_bad_manifest_not_json.zip", [("tests/UPDATE_TEST.txt", BODY)], mtext="isto nao e json")
    upd("update_bad_symlink_entry.zip", [(zi("tests/UPDATE_LINK.txt", SYMLINK_ATTR), b"../../../etc/passwd")])
    upd("update_bad_name_con.zip", [("tests/CON.txt", BODY)])
    upd("update_bad_name_ads.zip", [("tests/a.txt:stream", BODY)])
    upd("update_bad_name_trailing_dot.zip", [("tests/a.txt.", BODY)])
    upd("update_bad_name_short83.zip", [("tests/ABCDEF~1.TXT", BODY)])
    upd("update_bad_backslash.zip", [("tests\\UPDATE_TEST.txt", BODY)])
    upd("update_bad_requires_version.zip", [("tests/UPDATE_TEST.txt", BODY)], requires="9.9.9")
    upd("update_bad_infra_without_flag.zip", [("scripts/_infra_test.ps1", infra_ps1)], kind="infrastructure")
    upd("update_bad_infra_nonascii.zip", [("scripts/_infra_test.ps1", "# a\u00e7\u00e3o\r\n".encode("utf-8"))], kind="infrastructure")
    with open(os.path.join(OUT, "update_bad_corrupt.zip"), "wb") as f:
        f.write(b"PK\x03\x04" + b"\x00" * 20 + b"isto nao e um zip valido")
    for n in sorted(os.path.basename(p) for p in glob.glob(os.path.join(OUT, "update_bad_*.zip"))):
        allow = (n == "update_bad_infra_nonascii.zip")  # com a flag, deve cair na checagem estatica de ASCII
        cases.append((n, allow, False, "u"))
    cases = [c for c in cases]

    # ---------- Backups (Restore) ----------
    files = [("README.md", b"# teste\n"), ("docs/A.md", b"a\n"), (".git/HEAD", b"ref: refs/heads/main\n"), ("src/b.txt", b"b\n")]
    files_man = "".join("%s  %s\n" % (sha(d), n) for n, d in files)
    bkp("restore_ok.zip", files)
    cases.append(("restore_ok.zip", False, True, "r"))
    bad = {
        # manifesto SO com os arquivos unicos: o que deve barrar e a duplicata de entradas do ZIP, nao a do manifesto
        "restore_bad_duplicate.zip": dict(entries=files + [("docs/A.md", b"a2\n")], manifest=files_man),
        "restore_bad_duplicate_case.zip": dict(entries=files + [("DOCS/a.md", b"a\n")], manifest=files_man),
        "restore_bad_collision.zip": dict(entries=files + [("docs/A.md/inside.txt", b"x\n")]),
        "restore_bad_traversal.zip": dict(entries=files + [("../fora.txt", b"x\n")]),
        "restore_bad_symlink.zip": dict(entries=files + [(zi("link.txt", SYMLINK_ATTR), b"C:\\Windows\\System32")]),
        "restore_bad_name_con.zip": dict(entries=files + [("docs/NUL.txt", b"x\n")]),
        "restore_bad_name_ads.zip": dict(entries=files + [("docs/a.txt:s", b"x\n")]),
        "restore_bad_backslash.zip": dict(entries=files + [("docs\\B.md", b"x\n")]),
        "restore_bad_dir_entry.zip": dict(entries=files + [("docs/", b"")]),
        "restore_bad_unlisted.zip": dict(entries=files + [("extra.txt", b"x\n")],
                                         manifest="".join("%s  %s\n" % (sha(d), n) for n, d in files)),
        "restore_bad_missing.zip": dict(entries=files,
                                        manifest="".join("%s  %s\n" % (sha(d), n) for n, d in files) + "%s  nao-existe.txt\n" % sha(b"z")),
        "restore_bad_hash.zip": dict(entries=files, manifest="".join("%s  %s\n" % ("0" * 64, n) for n, d in files)),
        "restore_bad_manifest_duplicate.zip": dict(entries=files, mcopies=2),
        "restore_bad_manifest_garbage.zip": dict(entries=files, manifest="lixo sem hash\n"),
    }
    for n, kw in bad.items():
        bkp(n, **kw)
        cases.append((n, False, False, "r"))

    # ---------- Conferencia pelo modelo ----------
    errors = 0
    for name, allow, should_pass, kind in cases:
        p = os.path.join(OUT, name)
        probs = mu.verify(p, allow_infra=allow, current_version=VERSION) if kind == "u" else verify_backup(p)
        ok = (not probs) == should_pass
        errors += 0 if ok else 1
        print(("OK   " if ok else "ERRO ") + name + ("" if not probs else "   <- " + probs[0][:90]))
    print("\n%d fixtures; %d divergencia(s) do esperado." % (len(cases), errors))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
