#!/usr/bin/env python3
"""Importa o pacote de recuperacao validado, preservando o hotfix em historico separado."""
from __future__ import annotations
import csv, hashlib, shutil, stat, subprocess, sys, zipfile
from pathlib import Path, PurePosixPath

ROOT = Path.cwd()
ZIP_NAME = "AvalonBedrockOptimizer_export_2026-12-17.zip"
MANIFEST_NAME = "MANIFESTO_EXPORTACAO.csv"
REPORT_NAME = "RELATORIO_EXPORTACAO.md"
ZIP_SHA256 = "908539be8194f3e71bcd009a12772a0766c5bd7493eea6c307d7fd4b4ecc416d"
MANIFEST_SHA256 = "4c7c847ea5c0dcc0bc2da10c170c1df4d425e80aa0366304aa4e1c9cec13986a"
PREFIX = "AvalonBedrockOptimizer_export_2026-12-17/"
EXPECTED_BASE = "fbaaab3e2df113b514dcfbb1906bdf278863a790"
EXPECTED_HOTFIX = "158a5de2bfea951d67eb93632c69f3e9f0ee0f5f"

def fail(message):
    raise SystemExit("ERRO: " + message)

def sha256(data):
    return hashlib.sha256(data).hexdigest()

def git(*args):
    p = subprocess.run(["git", *args], cwd=ROOT, text=True, capture_output=True)
    if p.returncode:
        fail("git " + " ".join(args) + " falhou:\n" + p.stdout + "\n" + p.stderr)
    return p.stdout.strip()

def safe_relative(name):
    if "\\" in name:
        fail("caminho com barra invertida no ZIP: " + name)
    p = PurePosixPath(name)
    if p.is_absolute() or not p.parts or any(x in ("", ".", "..") for x in p.parts):
        fail("caminho inseguro no ZIP: " + name)
    return p

def copy_bytes(destination, data):
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(data)

def verify_and_extract():
    zip_path = ROOT / ZIP_NAME
    manifest_path = ROOT / MANIFEST_NAME
    report_path = ROOT / REPORT_NAME
    if not zip_path.is_file() or not manifest_path.is_file() or not report_path.is_file():
        fail("envie para a raiz do repositorio os tres arquivos: ZIP, manifesto e relatorio.")
    if sha256(zip_path.read_bytes()) != ZIP_SHA256:
        fail("SHA-256 do ZIP diferente do valor de referencia.")
    if sha256(manifest_path.read_bytes()) != MANIFEST_SHA256:
        fail("SHA-256 do manifesto diferente do valor de referencia.")

    with manifest_path.open("r", encoding="utf-8-sig", newline="") as f:
        rows = list(csv.DictReader(f))
    if len(rows) != 94:
        fail("manifesto deveria conter 94 entradas; encontrou " + str(len(rows)))
    expected = {}
    for row in rows:
        name = row.get("path", "")
        if not name or name in expected:
            fail("caminho ausente ou duplicado no manifesto: " + repr(name))
        expected[name] = (int(row["bytes"]), row["sha256"].lower())

    with zipfile.ZipFile(zip_path, "r") as z:
        bad = z.testzip()
        if bad:
            fail("CRC invalido no ZIP: " + bad)
        seen, actual = set(), {}
        for info in z.infolist():
            if info.is_dir():
                continue
            if not info.filename.startswith(PREFIX):
                fail("entrada fora da raiz esperada: " + info.filename)
            rel = info.filename[len(PREFIX):]
            safe_relative(rel)
            if rel.casefold() in seen:
                fail("caminho duplicado sem diferenca de caixa: " + rel)
            seen.add(rel.casefold())
            mode = (info.external_attr >> 16) & 0xFFFF
            if stat.S_ISLNK(mode):
                fail("link simbolico nao permitido no pacote: " + rel)
            data = z.read(info)
            actual[rel] = (len(data), sha256(data))
        if set(actual) != set(expected):
            missing = sorted(set(expected) - set(actual))
            extra = sorted(set(actual) - set(expected))
            fail("ZIP diverge do manifesto. Ausentes=" + repr(missing[:5]) + ", extras=" + repr(extra[:5]))
        for name, value in expected.items():
            if actual[name] != value:
                fail("tamanho/hash divergente: " + name)

        extracted, project_count = {}, 0
        for rel in expected:
            data = z.read(PREFIX + rel)
            if rel.startswith("project_v0.1.1_as_delivered/"):
                dest = rel[len("project_v0.1.1_as_delivered/"):]
                project_count += 1
            elif rel.startswith("project_docs_from_claude_project/"):
                dest = "recovery/project_docs/" + rel.split("/", 1)[1]
            elif rel.startswith("audit_and_task_documents/"):
                dest = "recovery/audits/" + rel.split("/", 1)[1]
            elif rel.startswith("unapplied_hotfix_NOT_APPLIED/"):
                dest = "recovery/unapplied_hotfix_NOT_APPLIED/" + rel.split("/", 1)[1]
            elif rel.startswith("recovered_from_session_log/"):
                dest = "recovery/session_log/" + rel.split("/", 1)[1]
            elif rel.startswith("release_artifacts/"):
                dest = "recovery/releases/" + rel.split("/", 1)[1]
            else:
                fail("grupo de arquivo nao reconhecido: " + rel)
            extracted[dest] = data
        if project_count != 74:
            fail("projeto v0.1.1 deveria ter 74 arquivos; encontrou " + str(project_count))
        for dest, data in extracted.items():
            copy_bytes(ROOT / dest, data)

    export_dir = ROOT / "recovery" / "export"
    export_dir.mkdir(parents=True, exist_ok=True)
    shutil.move(str(zip_path), str(export_dir / ZIP_NAME))
    shutil.move(str(manifest_path), str(export_dir / MANIFEST_NAME))
    shutil.move(str(report_path), str(export_dir / REPORT_NAME))

    notes = """# Recuperacao do Avalon Bedrock Optimizer

- Base importada: v0.1.1, extraida do ZIP original e validada contra o manifesto (94/94 entradas).
- Os 74 arquivos do projeto foram colocados na raiz do repositorio sem aplicar o hotfix.
- O hotfix Windows A/B permanece em recovery/unapplied_hotfix_NOT_APPLIED/ e no branch recovered-sandbox-history; ainda depende de validacao real no Windows PowerShell 5.1.
- O branch recovered-sandbox-history preserva os dois commits recuperados do bundle do sandbox. Os autores/metadados desse historico nao representam o Git perdido do computador.
- O Git original do PC, o commit e292023, a tag cp-0000, os commits anteriores do sandbox e alteracoes locais nao commitadas nao foram recuperados.
- Estado conhecido: Etapa 0 pendente; Etapa 1 nao iniciada. Nenhuma otimizacao de Minecraft esta incluida.
- O resultado do teste Windows deve ser consultado em GitHub Actions; a execucao em runner e uma nova validacao, nao uma prova retroativa dos testes no PC.
"""
    (ROOT / "recovery" / "IMPORT_NOTES.md").write_text(notes, encoding="utf-8", newline="\n")
    return ROOT / "recovery" / "unapplied_hotfix_NOT_APPLIED" / "sandbox_git_baseline_plus_hotfix.bundle"

def restore_bundle_history(bundle):
    if not bundle.is_file():
        fail("bundle recuperado nao encontrado.")
    git("bundle", "verify", str(bundle))
    branch_ref = "refs/heads/recovered-sandbox-history"
    if subprocess.run(["git", "show-ref", "--verify", "--quiet", branch_ref], cwd=ROOT).returncode:
        git("fetch", str(bundle), "refs/heads/master:" + branch_ref)
    if git("rev-parse", branch_ref) != EXPECTED_HOTFIX:
        fail("HEAD do historico recuperado nao corresponde ao commit esperado.")
    if git("rev-parse", branch_ref + "^") != EXPECTED_BASE:
        fail("commit-base do historico recuperado nao corresponde ao esperado.")
    tag_map = {
        "base-v0.1.1": "recovered-sandbox-base-v0.1.1",
        "hotfix-windows-a": "recovered-sandbox-hotfix-windows-a",
    }
    for source, target in tag_map.items():
        ref = "refs/tags/" + target
        if subprocess.run(["git", "show-ref", "--verify", "--quiet", ref], cwd=ROOT).returncode:
            git("fetch", str(bundle), "refs/tags/" + source + ":" + ref)
    if git("rev-parse", "refs/tags/recovered-sandbox-base-v0.1.1") != EXPECTED_BASE:
        fail("tag-base recuperada divergente.")
    if git("rev-parse", "refs/tags/recovered-sandbox-hotfix-windows-a") != EXPECTED_HOTFIX:
        fail("tag-hotfix recuperada divergente.")

def publish():
    git("add", "-A")
    if git("status", "--porcelain"):
        git("config", "user.name", "github-actions[bot]")
        git("config", "user.email", "41898282+github-actions[bot]@users.noreply.github.com")
        git("commit", "-m", "Import verified v0.1.1 project and recovery artifacts")
    git("push", "origin", "HEAD:main")
    git("push", "origin", "refs/heads/recovered-sandbox-history:refs/heads/recovered-sandbox-history")
    git("push", "origin", "refs/tags/recovered-sandbox-base-v0.1.1", "refs/tags/recovered-sandbox-hotfix-windows-a")

def main():
    zip_path = ROOT / ZIP_NAME
    imported = (ROOT / "recovery" / "IMPORT_NOTES.md").is_file()
    if zip_path.is_file():
        if imported:
            fail("estado inconsistente: ZIP de entrada existe, mas IMPORT_NOTES.md ja existe.")
        bundle = verify_and_extract()
    elif imported:
        bundle = ROOT / "recovery" / "unapplied_hotfix_NOT_APPLIED" / "sandbox_git_baseline_plus_hotfix.bundle"
    else:
        fail("ZIP de entrada nao encontrado na raiz do repositorio.")
    restore_bundle_history(bundle)
    publish()
    print("Importacao publicada: base v0.1.1 em main; historico parcial isolado em recovered-sandbox-history.")
    return 0

if __name__ == "__main__":
    sys.exit(main())
