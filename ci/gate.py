#!/usr/bin/env python3
"""Criterio de aprovacao da validacao Windows (ORDEM 05). Le o JSON ANTES e DEPOIS da bateria e decide.
Aprovado somente se: historico preservado; Validate.ps1 sem falhas; C01..C30 presentes, uma vez cada, todos PASS;
nenhum SKIP/FAIL em nenhum caso; ambiente PowerShell 5.1. Escreve resultados individuais no resumo da execucao."""
import json, os, re, sys

def load(p):
    with open(p, encoding="utf-8-sig") as f:
        return json.load(f)

def main():
    before_p, after_p, sha, out_dir = sys.argv[1:5]
    problems, rows = [], []
    before, after = load(before_p), load(after_p)
    rb, ra = before.get("runs", []), after.get("runs", [])
    if len(rb) >= 28:
        problems.append("TEST_RESULTS.json tem %d execucoes: o limite de 30 pode descartar historico" % len(rb))
    if ra[:len(rb)] != rb:
        problems.append("historico alterado: as execucoes anteriores nao foram preservadas identicas")
    new = ra[len(rb):]
    if len(new) != 2 or new[0].get("source") != "windows-validate.ps1" or new[1].get("source") != "windows-Test-Infrastructure.ps1":
        problems.append("esperadas exatamente 2 novas execucoes (Validate, Test-Infrastructure); ha %d: %s" % (len(new), [n.get("source") for n in new]))
    val = next((n for n in new if n.get("source") == "windows-validate.ps1"), None)
    run = next((n for n in new if n.get("source") == "windows-Test-Infrastructure.ps1"), None)
    if val is None or val.get("summary", {}).get("fail", 1) != 0:
        problems.append("Validate.ps1 nao passou ou nao foi registrado")
    ps = ""
    if run is None:
        problems.append("execucao de Test-Infrastructure.ps1 ausente do relatorio")
    else:
        ps = run.get("environment", "")
        if not re.match(r"PowerShell 5\.1\.", ps):
            problems.append("ambiente nao e Windows PowerShell 5.1: %r" % ps)
        seen = {}
        for c in run.get("checks", []):
            m = re.match(r"C(\d\d)-", c.get("id", ""))
            n = int(m.group(1)) if m else None
            rows.append((c.get("id"), c.get("status"), c.get("message", "")))
            if n is not None:
                seen[n] = seen.get(n, 0) + 1
            if c.get("status") != "PASS":
                problems.append("%s: %s" % (c.get("id"), c.get("status")))
        for n in range(1, 31):
            if seen.get(n, 0) != 1:
                problems.append("caso C%02d ausente ou duplicado (%d)" % (n, seen.get(n, 0)))
        s = run.get("summary", {})
        if s.get("fail", 1) != 0 or s.get("skip", 1) != 0:
            problems.append("resumo com falhas/ignorados: %s" % s)
    ok = not problems
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "verdict.json"), "w", encoding="utf-8") as f:
        json.dump({"approved": ok, "commit": sha, "powershell": ps, "problems": problems,
                   "cases": [{"id": r[0], "status": r[1]} for r in rows]}, f, indent=2)
    md = ["## %s - commit `%s`" % ("APROVADO" if ok else "NAO APROVADO", sha), "",
          "Ambiente: `%s`" % ps, ""]
    if problems:
        md += ["### Problemas"] + ["- " + p for p in problems] + [""]
    md += ["### Casos (Test-Infrastructure.ps1)", "", "| Caso | Status |", "|---|---|"]
    md += ["| %s | %s |" % (r[0], r[1]) for r in rows]
    fails = [r for r in rows if r[1] != "PASS"]
    if fails:
        md += ["", "### Detalhe dos casos que nao passaram", ""]
        md += ["- **%s** (%s): %s" % (r[0], r[1], r[2][:1500]) for r in fails]
    text = "\n".join(md) + "\n"
    with open(os.path.join(out_dir, "summary.md"), "w", encoding="utf-8") as f:
        f.write(text)
    sm = os.environ.get("GITHUB_STEP_SUMMARY")
    if sm:
        with open(sm, "a", encoding="utf-8") as f:
            f.write(text)
    print(text)
    return 0 if ok else 1

if __name__ == "__main__":
    sys.exit(main())
