"""Loader tolerante a // comentarios e virgulas finais (arquivos oficiais da Mojang usam JSONC)."""
import json, re

def loads(text):
    out, i, n, s = [], 0, len(text), False
    while i < n:
        c = text[i]
        if s:
            out.append(c)
            if c == '\\': out.append(text[i+1]); i += 1
            elif c == '"': s = False
        elif c == '"': s = True; out.append(c)
        elif text.startswith('//', i):
            while i < n and text[i] != '\n': i += 1
            continue
        elif text.startswith('/*', i):
            i = text.index('*/', i) + 1
        else: out.append(c)
        i += 1
    return json.loads(re.sub(r',(\s*[}\]])', r'\1', ''.join(out)))

def load(path):
    with open(path, encoding='utf-8-sig') as f: return loads(f.read())
