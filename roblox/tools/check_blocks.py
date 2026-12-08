"""Rough Luau syntax sanity check: block openers vs `end`, and bracket balance.

Not a parser: it is a cheap guard for files edited without Studio. Use luau-lsp
for real type checking. Run: python3 tools/check_blocks.py
"""
import glob
import re
import sys

def strip(src):
    out, i, n = [], 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith('--[[', i):
            j = src.find(']]', i); i = n if j < 0 else j + 2; continue
        if src.startswith('--', i):
            j = src.find('\n', i); i = n if j < 0 else j; continue
        if c in '"\'`':
            j = i + 1
            while j < n and src[j] != c:
                j += 2 if src[j] == '\\' else 1
            out.append('""'); i = j + 1; continue
        out.append(c); i += 1
    return ''.join(out)

bad = 0
for f in sorted(glob.glob('**/*.luau', recursive=True)):
    code = strip(open(f).read())
    depth, stack = 0, []
    for ln, line in enumerate(code.split('\n'), 1):
        s = line.strip()
        for tok in re.findall(r'\b(function|if|do|repeat|until|end|elseif)\b|[()\[\]{}]', line):
            pass
        words = re.findall(r'\b(function|if|do|repeat|until|end)\b', line)
        for w in words:
            if w == 'if':
                # statement-if starts the line; otherwise it's an if-expression (no end)
                if not re.match(r'^(if)\b', s):
                    continue
            if w in ('function', 'if', 'do', 'repeat'):
                depth += 1; stack.append((w, ln))
            elif w in ('end', 'until'):
                depth -= 1
                if stack: stack.pop()
                if depth < 0:
                    print(f'{f}:{ln}: unexpected end'); bad += 1; depth = 0
    for o, c in ('()', '[]', '{}'):
        if code.count(o) != code.count(c):
            print(f'{f}: unbalanced {o}{c}: {code.count(o)} vs {code.count(c)}'); bad += 1
    if depth != 0:
        print(f'{f}: {depth} unclosed block(s); last opened: {stack[-3:]}'); bad += 1
print('OK' if not bad else f'{bad} problem(s)')
sys.exit(1 if bad else 0)
