#!/usr/bin/env python3
"""Revisao estatica aproximada dos scripts .ps1 (para uso no sandbox, onde nao ha PowerShell).
NAO substitui o parser real (Validate.ps1 no Windows). Verifica: ASCII, CRLF, balanceamento de
(), {}, [], armadilha "$var:" em strings, padroes destrutivos/proibidos e "-and/-or" apos cmdlet sem parenteses.
Uso: python tools/lint_ps1.py scripts/*.ps1
"""
import re, sys

FORBIDDEN = [
    (r"Compress-Archive", "Compress-Archive (barras invertidas no PS 5.1)"),
    (r"reset\s+--hard", "git reset --hard"),
    (r"clean\s+-[a-z]*f", "git clean -f"),
    (r"Remove-Item[^\n]*-Recurse", "Remove-Item -Recurse"),
    (r"\brm\s+-rf\b|\brd\s+/s\b|\brmdir\s+/s\b", "remocao recursiva"),
    (r"Invoke-Expression|\biex\b", "Invoke-Expression"),
    (r"Invoke-WebRequest|Invoke-RestMethod|DownloadString|DownloadFile|Start-BitsTransfer", "acesso a rede"),
    (r"Set-ExecutionPolicy", "alteracao permanente de politica"),
]
SCOPES = {"env", "script", "global", "local", "private", "using", "variable", "function", "alias"}
CMDLET = re.compile(r"\b[A-Z][a-z]+-[A-Z][A-Za-z]+\b")


def strip(text):
    """Devolve (codigo_sem_strings_e_comentarios, [strings_duplas com linha])."""
    out, dq, i, n, line = [], [], 0, len(text), 1
    while i < n:
        c = text[i]
        if text.startswith("<#", i):
            j = text.find("#>", i)
            j = n if j < 0 else j + 2
            line += text.count("\n", i, j)
            out.append("\n" * text.count("\n", i, j)); i = j
        elif c == "#":
            j = text.find("\n", i); j = n if j < 0 else j
            i = j
        elif text.startswith('@"', i) or text.startswith("@'", i):
            q = c + text[i + 1]
            end = text.find("\n" + q[1] + "@", i)
            j = n if end < 0 else end + 3
            if q[1] == '"':
                dq.append((line, text[i:j]))
            line += text.count("\n", i, j); out.append("\n" * text.count("\n", i, j)); i = j
        elif c in "'\"":
            j = i + 1
            while j < n:
                if text[j] == "`" and c == '"':
                    j += 2; continue
                if text[j] == c:
                    if j + 1 < n and text[j + 1] == c:
                        j += 2; continue
                    break
                j += 1
            s = text[i:j + 1]
            if c == '"':
                dq.append((line, s))
            line += s.count("\n"); out.append('""' + "\n" * s.count("\n")); i = j + 1
        else:
            if c == "\n":
                line += 1
            out.append(c); i += 1
    return "".join(out), dq


def lint(path):
    raw = open(path, "rb").read()
    probs = []
    if any(b > 127 for b in raw):
        probs.append("contem bytes nao-ASCII")
    if b"\r\n" not in raw or re.search(rb"(?<!\r)\n", raw):
        probs.append("fim de linha nao e CRLF em todas as linhas")
    text = raw.decode("ascii", "replace").replace("\r\n", "\n")
    code, dq = strip(text)
    pairs, stack = {")": "(", "}": "{", "]": "["}, []
    for ln, ch in ((k + 1, c) for k, l in enumerate(code.split("\n")) for c in l):
        pass
    for ln, l in enumerate(code.split("\n"), 1):
        for ch in l:
            if ch in "({[":
                stack.append((ch, ln))
            elif ch in pairs:
                if not stack or stack[-1][0] != pairs[ch]:
                    probs.append(f"linha {ln}: '{ch}' sem par"); stack = []; break
                stack.pop()
    if stack:
        probs.append(f"'{stack[-1][0]}' aberto na linha {stack[-1][1]} nunca fechado")
    for ln, s in dq:
        for m in re.finditer(r"\$([A-Za-z_]\w*):(?!:)", s):
            if m.group(1).lower() not in SCOPES:
                probs.append(f"linha {ln}: '${m.group(1)}:' em string dupla (use ${{{m.group(1)}}}: ou -f)")
    nocomment = "\n".join(re.sub(r"(^|\s)#.*$", "", l) for l in text.split("\n"))
    for pat, why in FORBIDDEN:
        if re.search(pat, nocomment):
            probs.append("padrao proibido: " + why)
    for ln, l in enumerate(code.split("\n"), 1):
        m = re.match(r"\s*(?:\}\s*)?(?:if|elseif|while)\s*\(", l)
        if not m:
            continue
        d, k = 1, m.end()
        while k < len(l) and d:
            d += (l[k] == "(") - (l[k] == ")")
            k += 1
        depth, seen_cmd, cond = 0, False, l[m.end():k - 1]
        for tok in re.finditer(r"\(|\)|-and\b|-or\b|" + CMDLET.pattern, cond):
            t = tok.group(0)
            if t == "(":
                depth += 1
            elif t == ")":
                depth -= 1
            elif t in ("-and", "-or"):
                if depth == 0 and seen_cmd:
                    probs.append(f"linha {ln}: cmdlet seguido de {t} sem parenteses")
            elif depth == 0:
                seen_cmd = True
    return probs


bad = 0
for p in sys.argv[1:]:
    pr = lint(p)
    bad += bool(pr)
    print(("FALHA " if pr else "ok    ") + p)
    for x in pr:
        print("   - " + x)
sys.exit(1 if bad else 0)
