# Measures how close a single run file gets to LuaJIT's 65,536-constant ceiling.
# Parses the Lua table literal this mod writes (["k"]=v / [1]=v / "s" / 1.5 / true) into Python,
# rebuilds a worst-case Ante-39 run, and counts distinct string + number constants.
import io, os, sys

def parse(s, i):
    while i < len(s) and s[i] in ' \t\r\n':
        i += 1
    c = s[i]
    if c == '{':
        i += 1
        out = {}
        while True:
            while i < len(s) and s[i] in ' \t\r\n':
                i += 1
            if s[i] == '}':
                return out, i + 1
            assert s[i] == '[', 'expected key at %d: %r' % (i, s[i-10:i+10])
            i += 1
            if s[i] == '"':
                key, i = parse_str(s, i)
            else:
                j = i
                while s[j] not in ']':
                    j += 1
                key = int(s[i:j])
                i = j
            assert s[i] == ']'
            i += 1
            assert s[i] == '='
            i += 1
            val, i = parse(s, i)
            out[key] = val
            while i < len(s) and s[i] in ' \t\r\n':
                i += 1
            if s[i] == ',':
                i += 1
    if c == '"':
        return parse_str(s, i)
    if s.startswith('true', i):
        return True, i + 4
    if s.startswith('false', i):
        return False, i + 5
    j = i
    while j < len(s) and (s[j].isdigit() or s[j] in '+-.eE'):
        j += 1
    return float(s[i:j]) if ('.' in s[i:j] or 'e' in s[i:j].lower()) else int(s[i:j]), j

def parse_str(s, i):
    assert s[i] == '"'
    i += 1
    buf = []
    while s[i] != '"':
        if s[i] == '\\':
            i += 1
            m = {'n': '\n', 't': '\t', 'r': '\r'}
            buf.append(m.get(s[i], s[i]))
            i += 1
        else:
            buf.append(s[i])
            i += 1
    return ''.join(buf), i + 1

def consts(v, strs, nums):
    if isinstance(v, str):
        strs.add(v)
    elif isinstance(v, bool):
        pass
    elif isinstance(v, (int, float)):
        nums.add(v)
    elif isinstance(v, dict):
        for k, x in v.items():
            if isinstance(k, str):
                strs.add(k)
            consts(x, strs, nums)

def count(v):
    strs, nums = set(), set()
    consts(v, strs, nums)
    return len(strs), len(nums), len(strs) + len(nums)

def load(path):
    s = io.open(path, encoding='utf-8').read()
    i = s.find('{', s.find('return'))
    return parse(s, i)[0]

if __name__ == '__main__':
    if len(sys.argv) > 1:
        runs_dir = sys.argv[1]
    else:
        runs_dir = os.path.join(os.environ.get('APPDATA', ''), 'Balatro', 'comfort-run-history', 'runs')
    if not os.path.isdir(runs_dir):
        print('not a directory: %s' % runs_dir)
        sys.exit(1)
    for name in sorted(os.listdir(runs_dir)):
        if not name.endswith('.lua'):
            continue
        path = os.path.join(runs_dir, name)
        try:
            d = load(path)
        except Exception as e:
            print('%-8s parse failed: %s' % (name, e))
            continue
        parts = []
        for key in ['nodes', 'events', 'hands', 'final_deck', 'final_jokers', 'final_consumables']:
            v = d.get(key)
            if isinstance(v, dict) and v:
                parts.append('%s=%d/%d' % (key, len(v), count(v)[2]))
        total = count(d)[2]
        print('%-8s %7dB  consts=%-5d pct=%.1f%%  %s' % (
            name, os.path.getsize(path), total, 100.0 * total / 65536, '  '.join(parts)))

