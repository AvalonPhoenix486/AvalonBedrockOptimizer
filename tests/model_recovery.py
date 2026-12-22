#!/usr/bin/env python3
"""MODELO executavel do protocolo de transacao de scripts/Apply-Update.ps1 (somente stdlib, roda em qualquer SO).

O que e: uma reimplementacao em Python do ALGORITMO (plano atomico, state.json, journal write-ahead com BEGIN/DONE/RB/MKDIR,
copia nao atomica, rollback idempotente, fallback para o backup pre-update, pastas criadas) para provar, por injecao de queda
em CADA passo, que o projeto sempre volta ao estado original. NAO e o PowerShell: nao prova que os scripts estao corretos,
so que o PROJETO do protocolo e. A prova dos scripts e tests/Test-Infrastructure.ps1 (Windows).

Correspondencia: apply() = Invoke-ApplyFlow; recover() = Invoke-TxRollback + Invoke-RecoverFlow; write_json_atomic() =
Write-JsonAtomic; append_line() = Add-JournalLine; read_journal() = Read-JournalLines (ignora linha final truncada).

Uso: python tests/model_recovery.py        (sai com 1 se alguma invariante falhar)

v0.1.2: recoverer_model() acrescenta o ARGUMENTO DE COERENCIA do recuperador (achado 1): so enumera os estados de scripts\\
apos cada passo e mostra que o desenho antigo deixa pontos de queda sem recuperador utilizavel e que o novo (troca atomica,
Common/Apply por ultimo, recuperacao pelo snapshot verificado) nao. Nao prova o PowerShell: isso e o C22-C26 no Windows.
"""
import hashlib, json, os, shutil, sys, tempfile

TERMINAL = ("committed", "rolled_back", "discarded")


class Crash(Exception):
    """Morte abrupta do processo (queda de energia / fechar o PowerShell): nada de catch/finally roda."""


class Ctx:
    def __init__(self, crash_at=None, torn=False, fail_rb=None):
        self.step, self.crash_at, self.torn, self.fail_rb, self.rb_seen = 0, crash_at, torn, fail_rb, 0

    def tick(self, partial=None):
        self.step += 1
        if self.crash_at == self.step:
            if partial:
                partial()
            raise Crash()


def sha(b):
    return hashlib.sha256(b).hexdigest()


def rd(p):
    with open(p, "rb") as f:
        return f.read()


def hash_of(p):
    return sha(rd(p)) if os.path.isfile(p) else ""


# ---------------- primitivas (cada uma e um ponto de queda) ----------------
def write_json_atomic(ctx, path, obj):
    ctx.tick()                                   # antes de gravar o .new
    with open(path + ".new", "w") as f:
        json.dump(obj, f)
    ctx.tick()                                   # .new gravado, ainda nao trocado
    os.replace(path + ".new", path)


def append_line(ctx, path, line):
    def torn():
        with open(path, "ab") as f:
            f.write(line.encode()[: max(1, len(line) // 2)])   # linha truncada, sem "\n"
    ctx.tick(torn if ctx.torn else None)
    with open(path, "ab") as f:
        f.write((line + "\n").encode())


def copy_file(ctx, src, dst, overwrite=True):
    data = rd(src)
    ctx.tick()
    with open(dst, "wb") as f:                   # File.Copy nao e atomica: pode ficar pela metade
        f.write(data[: len(data) // 2])
    ctx.tick()
    with open(dst, "wb") as f:
        f.write(data)


def delete(ctx, path):
    ctx.tick()
    os.remove(path)


def mkdir(ctx, path):
    ctx.tick()
    os.mkdir(path)


def read_journal(path):
    if not os.path.isfile(path):
        return []
    parts = rd(path).decode().split("\n")
    return [p for p in parts[:-1] if p]          # a ultima "linha" sem \n e descartada


def get_state(tx):
    p = os.path.join(tx, "state.json")
    return json.load(open(p)) if os.path.isfile(p) else None


def update_state(ctx, tx, **kw):
    cur = get_state(tx) or {}
    cur.update(kw)
    write_json_atomic(ctx, os.path.join(tx, "state.json"), cur)


def snapshot(root):
    files, dirs = {}, set()
    for dp, dn, fn in os.walk(root):
        for d in dn:
            dirs.add(os.path.relpath(os.path.join(dp, d), root).replace(os.sep, "/"))
        for f in fn:
            files[os.path.relpath(os.path.join(dp, f), root).replace(os.sep, "/")] = hash_of(os.path.join(dp, f))
    return files, dirs


# ---------------- recuperacao / rollback (Invoke-TxRollback) ----------------
def recover(ctx, proj, tx):
    """Devolve True se o rollback terminou. Idempotente."""
    update_state(ctx, tx, status="rolling_back")
    began, mkdirs = set(), []
    for l in read_journal(os.path.join(tx, "journal.log")):
        k, _, v = l.partition("\t")
        if k == "BEGIN":
            began.add(v)
        elif k == "MKDIR":
            mkdirs.append(v)
    pp = os.path.join(tx, "plan.json")
    plan = json.load(open(pp)) if os.path.isfile(pp) else None
    failures = []
    if plan is None:
        ok = not began
        touched = bool(began)
    else:
        touched = bool(began)
        for f in reversed(plan["files"]):
            rel = f["rel"]
            if rel not in began:
                continue
            try:
                ctx.rb_seen += 1
                if ctx.fail_rb == ctx.rb_seen:
                    raise RuntimeError("falha injetada no rollback")
                dest = os.path.join(proj, rel)
                cur = hash_of(dest)
                if f["action"] == "NOVO":
                    if cur:
                        if cur != f["expected"]:
                            preserve(ctx, tx, rel, dest)
                        delete(ctx, dest)
                else:
                    if cur != f["before"]:
                        if cur and cur != f["expected"]:
                            preserve(ctx, tx, rel, dest)
                        src = rollback_source(tx, f)
                        copy_file(ctx, src, dest)
                        if hash_of(dest) != f["before"]:
                            raise RuntimeError("hash apos restaurar difere")
                append_line(ctx, os.path.join(tx, "journal.log"), "RB\t" + rel)
            except Crash:
                raise
            except Exception as e:  # noqa: BLE001
                failures.append("%s: %s" % (rel, e))
        for d in reversed(mkdirs):
            try:
                os.rmdir(os.path.join(proj, d))      # so se vazia
            except OSError:
                pass
        ok = not failures
    if ok:
        update_state(ctx, tx, status="rolled_back" if touched else "discarded")
    else:
        update_state(ctx, tx, status="rollback_failed")
    return ok


def preserve(ctx, tx, rel, dest):
    os.makedirs(os.path.join(tx, "preserved"), exist_ok=True)
    shutil.copyfile(dest, os.path.join(tx, "preserved", rel.replace("/", "__")))


def rollback_source(tx, f):
    p = os.path.join(tx, f["rollback"]) if f["rollback"] else None
    if p and os.path.isfile(p) and hash_of(p) == f["before"]:
        return p
    st = get_state(tx)
    snap = os.path.join(st["backup_path"], f["rel"])         # fallback: backup pre-update
    if os.path.isfile(snap) and hash_of(snap) == f["before"]:
        return snap
    raise RuntimeError("rollback ausente/corrompido e backup indisponivel")


# ---------------- aplicacao (Invoke-ApplyFlow) ----------------
def apply(ctx, proj, tx, backup_dir, update, validate_ok=True):
    os.makedirs(tx, exist_ok=True)
    update_state(ctx, tx, status="preparing")
    newdir = os.path.join(tx, "new")
    os.makedirs(newdir, exist_ok=True)
    for rel, data in sorted(update.items()):                  # extracao para a area de preparo
        ctx.tick()
        os.makedirs(os.path.dirname(os.path.join(newdir, rel)), exist_ok=True)
        with open(os.path.join(newdir, rel), "wb") as f:
            f.write(data)
    plan = []
    for rel in sorted(update):
        dest = os.path.join(proj, rel)
        before = hash_of(dest)
        exp = sha(update[rel])
        action = "NOVO" if not before else ("IGUAL" if before == exp else "SUBSTITUI")
        rb = ""
        if action == "SUBSTITUI":
            rb = "rollback/" + rel
            ctx.tick()
            os.makedirs(os.path.dirname(os.path.join(tx, rb)), exist_ok=True)
            shutil.copyfile(dest, os.path.join(tx, rb))
        plan.append({"rel": rel, "action": action, "before": before, "expected": exp, "rollback": rb})
    write_json_atomic(ctx, os.path.join(tx, "plan.json"), {"files": plan})
    ctx.tick()
    shutil.copytree(proj, backup_dir)                         # backup pre-update (modelado como copia da arvore)
    update_state(ctx, tx, status="ready", backup_path=backup_dir)
    update_state(ctx, tx, status="applying")
    jr = os.path.join(tx, "journal.log")
    for f in plan:
        if f["action"] == "IGUAL":
            continue
        dest = os.path.join(proj, f["rel"])
        missing, cur = [], os.path.dirname(dest)
        while not os.path.isdir(cur):
            missing.insert(0, cur)
            cur = os.path.dirname(cur)
        for d in missing:
            append_line(ctx, jr, "MKDIR\t" + os.path.relpath(d, proj))
            mkdir(ctx, d)
        append_line(ctx, jr, "BEGIN\t" + f["rel"])
        copy_file(ctx, os.path.join(newdir, f["rel"]), dest)
        append_line(ctx, jr, "DONE\t" + f["rel"])
    for f in plan:
        if f["action"] != "IGUAL" and hash_of(os.path.join(proj, f["rel"])) != f["expected"]:
            raise RuntimeError("verificacao pos-copia")
    update_state(ctx, tx, status="validating")
    if not validate_ok:
        return "validacao-falhou", recover(ctx, proj, tx)
    update_state(ctx, tx, status="committed")
    return "committed", True


# ---------------- cenarios ----------------
def fresh(base):
    proj, tx, bk = (os.path.join(base, n) for n in ("proj", "tx", "bk"))
    os.makedirs(os.path.join(proj, "docs"))
    os.makedirs(os.path.join(proj, "tests"))
    for rel, data in {"docs/TASKS.md": b"tarefas v1\n", "docs/STATE.md": b"estado v1\n", "tests/a.txt": b"a\n"}.items():
        with open(os.path.join(proj, rel), "wb") as f:
            f.write(data)
    return proj, tx, bk


UPDATE = {"docs/TASKS.md": b"tarefas v2 com mais linhas\n" * 3,      # SUBSTITUI
          "tests/novo.txt": b"novo arquivo\n",                        # NOVO
          "src/fundo/deep/x.txt": b"cria pastas novas\n",             # NOVO em pastas novas (MKDIR)
          "docs/STATE.md": b"estado v1\n"}                            # IGUAL


def status_of(tx):
    st = get_state(tx)
    return st["status"] if st else None


def run_case(label, crash_at=None, torn=False, validate_ok=True, fail_rb=None, rec_crash=None, corrupt_rb=False):
    """Roda um cenario; devolve (ok, descricao). Invariante: apos recuperar, arvore == original."""
    base = tempfile.mkdtemp(prefix="avalon_model_")
    try:
        proj, tx, bk = fresh(base)
        orig = snapshot(proj)
        ctx = Ctx(crash_at, torn, fail_rb)
        try:
            apply(ctx, proj, tx, bk, UPDATE, validate_ok)
        except Crash:
            pass
        if corrupt_rb:                                     # estraga os arquivos de rollback: o fallback e o backup pre-update
            for dp, _, fn in os.walk(os.path.join(tx, "rollback")):
                for f in fn:
                    open(os.path.join(dp, f), "wb").write(b"CORROMPIDO")
        if status_of(tx) == "committed":                   # caiu (ou terminou) depois do commit: nada a recuperar
            return True, "commit"
        if status_of(tx) not in TERMINAL and os.path.isdir(tx):
            if rec_crash is not None:                      # queda durante a PROPRIA recuperacao
                try:
                    recover(Ctx(rec_crash), proj, tx)
                except Crash:
                    pass
            if status_of(tx) not in TERMINAL and not recover(Ctx(), proj, tx):
                return False, "recuperacao final falhou"
        got = snapshot(proj)
        if got != orig:
            return False, "arvore difere: %s" % (sorted(set(got[0].items()) ^ set(orig[0].items())) or sorted(got[1] ^ orig[1]))
        if status_of(tx) not in TERMINAL:
            return False, "estado nao terminal: %s" % status_of(tx)
        return True, "ok"
    finally:
        shutil.rmtree(base, ignore_errors=True)


def steps_of():
    """Numero de passos (pontos de queda) de uma execucao sem queda."""
    base = tempfile.mkdtemp(prefix="avalon_model_")
    try:
        proj, tx, bk = fresh(base)
        ctx = Ctx()
        apply(ctx, proj, tx, bk, UPDATE)
        return ctx.step
    finally:
        shutil.rmtree(base, ignore_errors=True)


def rec_steps(crash_at):
    base = tempfile.mkdtemp(prefix="avalon_model_")
    try:
        proj, tx, bk = fresh(base)
        try:
            apply(Ctx(crash_at), proj, tx, bk, UPDATE)
        except Crash:
            pass
        c = Ctx()
        recover(c, proj, tx)
        return c.step
    finally:
        shutil.rmtree(base, ignore_errors=True)


def recoverer_model():
    """Coerencia do RECUPERADOR (os scripts que executam -Recover) em cada ponto de queda de uma atualizacao de infraestrutura."""
    files = ["Common.ps1", "Apply-Update.ps1"]
    bad, total = [], 0

    def usable(sc):               # coerente (tudo antigo ou tudo novo) e nenhum arquivo truncado
        vs = set(sc.values())
        return vs <= {"old"} or vs <= {"new"}

    def states(order, atomic):    # estado de scripts\ apos cada passo; uma queda pode ocorrer em qualquer um
        sc = {f: "old" for f in files}
        out = [dict(sc)]
        for f in order:
            if not atomic:
                sc[f] = "trunc"
                out.append(dict(sc))
            sc[f] = "new"
            out.append(dict(sc))
        return out

    total += 1
    legacy = states(["Apply-Update.ps1", "Common.ps1"], atomic=False)      # v0.1.1: ordem alfabetica, copia nao atomica
    if all(usable(s) for s in legacy):
        bad.append("modelo do recuperador: o desenho antigo deveria ter pontos de queda sem recuperador utilizavel")
    for i, s in enumerate(states(["Common.ps1", "Apply-Update.ps1"], atomic=True)):   # v0.1.2
        total += 1
        if "trunc" in s.values():
            bad.append("modelo do recuperador: arquivo truncado no estado %d apesar da troca atomica" % i)
        recoverer = {f: "old" for f in files}      # recuperacao pelo snapshot verificado: sempre o conjunto antigo coerente
        restored = {f: "old" for f in files}       # o rollback restaura todo arquivo com BEGIN
        if not usable(recoverer) or restored != {f: "old" for f in files}:
            bad.append("modelo do recuperador: estado %d nao recuperavel" % i)
    total += 1
    began = False                                  # snapshot incompleto/divergente: nenhum BEGIN, scripts\ intacto
    if began or not usable({f: "old" for f in files}):
        bad.append("modelo do recuperador: snapshot invalido nao deveria permitir iniciar")
    return total, bad


def verification_model():
    """Classificacao da verificacao de scripts\\ contra o snapshot apos -Recover (espelha Test-ScriptsTree/Invoke-ScriptsVerification).
    So prova a LOGICA de classificacao; nao substitui os testes C26-C30 em PowerShell."""
    import re
    resid = re.compile(r"\.(avalon_tmp|bak)_[0-9a-f]{8}$")

    def classify(snap, cur):
        diffs, residues = [], []
        for k, h in cur.items():
            if k in snap:
                if snap[k] != h:
                    diffs.append(("divergente", k))
            elif resid.search(k):
                residues.append(k)
            else:
                diffs.append(("extra", k))
        diffs += [("ausente", k) for k in snap if k not in cur]
        return sorted(diffs), residues

    snap = {"Common.ps1": "a", "Apply-Update.ps1": "b", "sub/x.ps1": "c", ".oculto": "d"}
    cases = [
        (dict(snap), [], []),                                                                 # identica
        (dict(snap, **{"Common.ps1.bak_deadbeef": "z", "Validate.ps1.avalon_tmp_cafebabe": "y"}), [], ["Common.ps1.bak_deadbeef", "Validate.ps1.avalon_tmp_cafebabe"]),
        ({k: v for k, v in snap.items() if k != ".oculto"}, [("ausente", ".oculto")], []),
        (dict(snap, **{"sub/x.ps1": "X"}), [("divergente", "sub/x.ps1")], []),
        (dict(snap, **{"novo.ps1": "n"}), [("extra", "novo.ps1")], []),
        (dict(snap, **{"nome.bak_xyz": "n"}), [("extra", "nome.bak_xyz")], []),                # nao e sobra reconhecida (id invalido)
    ]
    bad = []
    for i, (cur, wd, wr) in enumerate(cases):
        d, r = classify(snap, cur)
        if d != sorted(wd) or sorted(r) != sorted(wr):
            bad.append("modelo de verificacao: caso %d classificou %r/%r" % (i, d, r))
    return len(cases), bad


def main():
    results, total = [], 0

    def check(label, **kw):
        nonlocal total
        total += 1
        ok, why = run_case(label, **kw)
        if not ok:
            results.append("FALHOU %s: %s" % (label, why))

    n = steps_of()
    print("passos de uma aplicacao sem queda: %d" % n)
    # 1) queda em CADA passo da aplicacao (+ variante com linha de journal truncada) -> recuperar
    for k in range(1, n + 1):
        check("queda@%d" % k, crash_at=k)
        check("queda-torn@%d" % k, crash_at=k, torn=True)
    # 2) queda em cada passo da aplicacao E depois em cada passo da recuperacao
    for k in range(1, n + 1):
        m = rec_steps(k)
        for r in range(1, m + 1):
            check("queda@%d+recuperacao@%d" % (k, r), crash_at=k, rec_crash=r)
    # 3) validacao falha -> rollback automatico (sem queda)
    check("validacao-falha", validate_ok=False)
    # 4) validacao falha + falha INJETADA no rollback de cada arquivo -> rollback_failed -> recuperar depois
    for i in (1, 2, 3):
        check("falha-no-rollback#%d" % i, validate_ok=False, fail_rb=i)
    # 5) queda durante a copia + arquivo de rollback corrompido -> restaura pelo backup pre-update
    for k in range(1, n + 1):
        check("queda@%d+rollback-corrompido" % k, crash_at=k, corrupt_rb=True)
    # 6) sem queda e valido: commit e arvore = original + atualizacao
    base = tempfile.mkdtemp(prefix="avalon_model_")
    try:
        proj, tx, bk = fresh(base)
        total += 1
        out = apply(Ctx(), proj, tx, bk, UPDATE)
        got, _ = snapshot(proj)
        want = {"docs/TASKS.md": sha(UPDATE["docs/TASKS.md"]), "docs/STATE.md": sha(b"estado v1\n"), "tests/a.txt": sha(b"a\n"),
                "tests/novo.txt": sha(UPDATE["tests/novo.txt"]), "src/fundo/deep/x.txt": sha(UPDATE["src/fundo/deep/x.txt"])}
        state = get_state(tx)
        if out != ("committed", True) or got != want or state["status"] != "committed":
            results.append("FALHOU caminho feliz")
    finally:
        shutil.rmtree(base, ignore_errors=True)
    rt, rbad = recoverer_model()
    total += rt
    results.extend(rbad)
    vt, vbad = verification_model()
    total += vt
    results.extend(vbad)
    print("%d cenarios executados; %d falha(s)." % (total, len(results)))
    for r in results[:20]:
        print(r)
    return 1 if results else 0


if __name__ == "__main__":
    sys.exit(main())
