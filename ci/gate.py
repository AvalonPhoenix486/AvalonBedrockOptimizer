#!/usr/bin/env python3
"""Criterio de aprovacao da validacao Windows (ORDEM 05/06).
Veredito:
  APROVADO      exit 0  todos os criterios atendidos
  REPROVADO     exit 1  defeito do projeto/testes (FAIL, SKIP, caso ausente, historico alterado, lint/modelo falhou, ...)
  INCONCLUSIVO  exit 2  falha de infraestrutura/configuracao do runner (checkout, SHA, PowerShell != 5.1, processo morto,
                        cancelamento/timeout, sem relatorio): NAO e prova de defeito do projeto e NAO e aprovacao.
Uso: gate.py <before.json> <after.json> <sha> <out_dir> <src_dir> <logs_dir>   (env STEPS_JSON = toJSON(steps))"""
import json, os, re, sys

INFRA_STEPS = [("cand", "resolver candidato"), ("checkout_cand", "checkout do candidato"),
               ("confirm", "confirmacao de SHA/PowerShell 5.1"), ("setup_py", "setup-python")]


def load(p):
    with open(p, encoding="utf-8-sig") as f:
        return json.load(f)


def main():
    before_p, after_p, sha, out_dir, src, logs = sys.argv[1:7]
    steps = json.loads(os.environ.get("STEPS_JSON") or "{}")
    oc = lambda k: steps.get(k, {}).get("outcome", "ausente")
    infra, proj, rows = [], [], []
    os.makedirs(out_dir, exist_ok=True)

    # ---- falhas de infraestrutura / configuracao (nao sao defeito do projeto) ----
    for k, label in INFRA_STEPS:
        if oc(k) != "success":
            infra.append("passo '%s' terminou como %s" % (label, oc(k)))
    for k, label in (("validate", "Validate.ps1"), ("infra", "Test-Infrastructure.ps1")):
        if oc(k) in ("cancelled", "skipped", "ausente"):
            infra.append("passo '%s' nao executou ate o fim (%s): cancelamento/timeout ou etapa anterior" % (label, oc(k)))
    rf = os.path.join(logs, "runner_failure.txt")
    if os.path.exists(rf):
        infra.append("processo filho sem codigo de saida ou sem resumo (runner): " + open(rf, encoding="utf-8").read().strip())
    post = os.path.join(logs, "post_status.txt")
    if not os.path.exists(post):
        infra.append("verificacao pos-teste (post_status.txt) ausente")
    else:
        pl = [l.rstrip("\r\n") for l in open(post, encoding="utf-8-sig") if l.strip()]
        if not pl or pl[0] != sha:
            infra.append("HEAD apos os testes (%s) difere do SHA solicitado" % (pl[0] if pl else "?"))
        extra = [l for l in pl[1:] if l.strip() != "M reports/TEST_RESULTS.json"]
        if extra:
            proj.append("os testes alteraram arquivos do projeto alem de reports/TEST_RESULTS.json: %s" % extra)
    if not (os.path.exists(before_p) and os.path.exists(after_p)):
        infra.append("relatorio JSON antes/depois ausente")

    ps = ""
    required = []
    if not infra:
        # ---- criterios do projeto ----
        if oc("py_checks") != "success":
            proj.append("lint/modelo Python/fixtures falharam (passo py_checks: %s)" % oc("py_checks"))
        before, after = load(before_p), load(after_p)
        rb, ra = before.get("runs", []), after.get("runs", [])
        if len(rb) >= 28:
            proj.append("TEST_RESULTS.json tem %d execucoes: o limite de 30 pode descartar historico" % len(rb))
        if ra[:len(rb)] != rb:
            proj.append("historico alterado: as execucoes anteriores nao foram preservadas identicas")
        new = ra[len(rb):]
        if [n.get("source") for n in new] != ["windows-validate.ps1", "windows-Test-Infrastructure.ps1"]:
            proj.append("esperadas 2 novas execucoes (Validate, Test-Infrastructure); obtidas: %s" % [n.get("source") for n in new])
        val = next((n for n in new if n.get("source") == "windows-validate.ps1"), None)
        run = next((n for n in new if n.get("source") == "windows-Test-Infrastructure.ps1"), None)
        if oc("validate") != "success" or val is None or val.get("summary", {}).get("fail", 1) != 0:
            proj.append("Validate.ps1 nao passou (passo: %s)" % oc("validate"))
        # casos definidos no candidato: exige C01..Cmax (>=30), todos presentes uma vez
        tf = open(os.path.join(src, "tests", "Test-Infrastructure.ps1"), encoding="ascii", errors="replace").read()
        defined = sorted(set(int(x) for x in re.findall(r"Invoke-Case 'C(\d\d)-", tf)))
        if not defined or defined != list(range(1, defined[-1] + 1)) or defined[-1] < 30:
            proj.append("casos definidos no candidato nao formam C01..Cn (n>=30): %s" % defined)
        required = defined
        if run is None:
            proj.append("execucao de Test-Infrastructure.ps1 ausente do relatorio")
        else:
            ps = run.get("environment", "")
            if not re.match(r"PowerShell 5\.1\.", ps):
                proj.append("ambiente do relatorio nao e Windows PowerShell 5.1: %r" % ps)
            seen = {}
            for c in run.get("checks", []):
                m = re.match(r"C(\d\d)-", c.get("id", ""))
                if m:
                    seen[int(m.group(1))] = seen.get(int(m.group(1)), 0) + 1
                rows.append((c.get("id"), c.get("status"), c.get("message", "")))
                if c.get("status") != "PASS":
                    proj.append("%s: %s" % (c.get("id"), c.get("status")))
            for n in required:
                if seen.get(n, 0) != 1:
                    proj.append("caso C%02d ausente ou duplicado no relatorio (%d)" % (n, seen.get(n, 0)))
            extra_ids = [k for k in seen if k not in required]
            if extra_ids:
                proj.append("casos no relatorio que o candidato nao define: %s" % extra_ids)
            s = run.get("summary", {})
            if s.get("fail", 1) != 0 or s.get("skip", 1) != 0:
                proj.append("resumo com falhas/ignorados: %s" % s)
        if oc("infra") != "success" and not proj:
            proj.append("Test-Infrastructure.ps1 terminou com codigo de saida diferente de 0")

    if infra:
        verdict, code = "INCONCLUSIVO", 2
    elif proj:
        verdict, code = "REPROVADO", 1
    else:
        verdict, code = "APROVADO", 0
    with open(os.path.join(out_dir, "verdict.json"), "w", encoding="utf-8") as f:
        json.dump({"verdict": verdict, "commit": sha, "powershell": ps, "infra_problems": infra, "project_problems": proj,
                   "required_cases": required, "cases": [{"id": r[0], "status": r[1]} for r in rows]}, f, indent=2)
    md = ["## %s - commit `%s`" % (verdict, sha), ""]
    if verdict == "INCONCLUSIVO":
        md += ["**Falha de infraestrutura/configuracao do runner. Nao prova defeito do projeto e nao e aprovacao.**", ""]
    md += ["Ambiente: `%s`" % ps, "Casos exigidos: %s" % ("C01..C%02d" % required[-1] if required else "n/d"), ""]
    if infra:
        md += ["### Problemas de infraestrutura"] + ["- " + p for p in infra] + [""]
    if proj:
        md += ["### Problemas do projeto"] + ["- " + p for p in proj] + [""]
    md += ["### Casos (Test-Infrastructure.ps1)", "", "| Caso | Status |", "|---|---|"] + ["| %s | %s |" % (r[0], r[1]) for r in rows]
    bad = [r for r in rows if r[1] != "PASS"]
    if bad:
        md += ["", "### Detalhe dos casos que nao passaram", ""] + ["- **%s** (%s): %s" % (r[0], r[1], r[2][:1500]) for r in bad]
    text = "\n".join(md) + "\n"
    with open(os.path.join(out_dir, "summary.md"), "w", encoding="utf-8") as f:
        f.write(text)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
            f.write(text)
    print(text)
    return code


if __name__ == "__main__":
    sys.exit(main())
