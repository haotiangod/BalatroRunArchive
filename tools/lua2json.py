#!/usr/bin/env python3
"""
lua2json.py - convert BalatroRunArchive's Lua-serialised runs into JSON / CSV.

The mod stores each run as a Lua chunk (`return {...}`) because the game reads it back with
`load()`. That is convenient inside Balatro and awkward everywhere else, so this script parses
the chunks without running them and writes plain JSON plus two flat CSV tables.

Usage:
    python lua2json.py                      # auto-detect %APPDATA%\\Balatro\\comfort-run-history
    python lua2json.py <data-dir>           # any directory holding index.lua and runs\\
    python lua2json.py <data-dir> <out-dir> # explicit output directory

Output (default: <data-dir>/export):
    runs.json      every run, complete, exactly as stored
    runs.csv       one row per run - result, deck, stake, ante, score, times
    nodes.csv      one row per blind - chips, money, hands left, and the shop of that blind
"""

import csv
import json
import os
import sys

# ---------------------------------------------------------------------------- Lua table parser


class LuaParser:
    """Minimal reader for the subset the mod writes: tables, strings, numbers, booleans, nil."""

    def __init__(self, text):
        self.s = text
        self.i = 0
        self.n = len(text)

    def error(self, msg):
        snippet = self.s[max(0, self.i - 20):self.i + 40]
        raise ValueError('%s at offset %d: %r' % (msg, self.i, snippet))

    def skip_ws(self):
        while self.i < self.n and self.s[self.i] in ' \t\r\n':
            self.i += 1

    def parse(self):
        self.skip_ws()
        value = self.parse_value()
        self.skip_ws()
        return value

    def parse_value(self):
        self.skip_ws()
        if self.i >= self.n:
            self.error('unexpected end of input')
        c = self.s[self.i]
        if c == '{':
            return self.parse_table()
        if c == '"' or c == "'":
            return self.parse_string()
        if self.s.startswith('true', self.i):
            self.i += 4
            return True
        if self.s.startswith('false', self.i):
            self.i += 5
            return False
        if self.s.startswith('nil', self.i):
            self.i += 3
            return None
        return self.parse_number()

    def parse_string(self):
        quote = self.s[self.i]
        self.i += 1
        out = []
        while self.i < self.n:
            c = self.s[self.i]
            if c == '\\':
                if self.i + 1 >= self.n:
                    self.error('dangling escape')
                d = self.s[self.i + 1]
                if d == 'n':
                    out.append('\n')
                    self.i += 2
                elif d == 'r':
                    out.append('\r')
                    self.i += 2
                elif d == 't':
                    out.append('\t')
                    self.i += 2
                elif d == '"':
                    out.append('"')
                    self.i += 2
                elif d == "'":
                    out.append("'")
                    self.i += 2
                elif d == '\\':
                    out.append('\\')
                    self.i += 2
                elif d == '\n':
                    out.append('\n')  # Lua %q escapes a newline as backslash + real newline
                    self.i += 2
                elif d.isdigit():
                    digits = ''
                    j = self.i + 1
                    while j < self.n and self.s[j].isdigit() and len(digits) < 3:
                        digits += self.s[j]
                        j += 1
                    out.append(chr(int(digits)))
                    self.i = j
                else:
                    out.append(d)
                    self.i += 2
            elif c == quote:
                self.i += 1
                return ''.join(out)
            else:
                out.append(c)
                self.i += 1
        self.error('unterminated string')

    def parse_number(self):
        start = self.i
        if self.i < self.n and self.s[self.i] in '+-':
            self.i += 1
        while self.i < self.n and (self.s[self.i].isdigit() or self.s[self.i] in '.eE+-'):
            self.i += 1
        raw = self.s[start:self.i]
        if not raw or raw in '+-':
            self.error('bad number')
        try:
            if '.' in raw or 'e' in raw or 'E' in raw:
                return float(raw)
            return int(raw)
        except ValueError:
            self.error('bad number %r' % raw)

    def parse_table(self):
        if self.s[self.i] != '{':
            self.error('expected {')
        self.i += 1
        keyed = {}
        array = []
        has_array = False

        while True:
            self.skip_ws()
            if self.i >= self.n:
                self.error('unterminated table')
            if self.s[self.i] == '}':
                self.i += 1
                break

            if self.s[self.i] == '[':
                self.i += 1
                key = self.parse_value()
                self.skip_ws()
                if self.i >= self.n or self.s[self.i] != ']':
                    self.error("expected ]")
                self.i += 1
                self.skip_ws()
                if self.i >= self.n or self.s[self.i] != '=':
                    self.error("expected = after key")
                self.i += 1
                keyed[str(key)] = self.parse_value()
            else:
                array.append(self.parse_value())
                has_array = True

            self.skip_ws()
            if self.i < self.n and self.s[self.i] == ',':
                self.i += 1
            elif self.i < self.n and self.s[self.i] == '}':
                continue
            else:
                self.error("expected , or }")

        # A pure 1..n integer-keyed table is an array in Lua; turn it into a JSON list.
        if keyed and not has_array:
            if all(k.isdigit() and int(k) >= 1 for k in keyed):
                top = max(int(k) for k in keyed)
                if top == len(keyed):
                    return [keyed[str(i)] for i in range(1, top + 1)]
        if has_array and not keyed:
            return array
        if has_array:
            # mixed: keep positional values under 1..n and the rest by key
            merged = {str(i + 1): v for i, v in enumerate(array)}
            merged.update(keyed)
            return merged
        return keyed


def load_lua(path):
    with open(path, 'r', encoding='utf-8') as fh:
        raw = fh.read().strip()
    if raw.startswith('\ufeff'):
        raw = raw[1:]
    if raw.startswith('return'):
        raw = raw[len('return'):]
    return LuaParser(raw).parse()


# ---------------------------------------------------------------------------- flattening


def text_of(value):
    if value is None:
        return ''
    if isinstance(value, bool):
        return 'true' if value else 'false'
    return str(value)


def run_row(run):
    return {
        'id': run.get('id'),
        'result': run.get('result') or run.get('status'),
        'won': text_of(run.get('won')),
        'deck': run.get('deck_name') or run.get('deck_key'),
        'stake': run.get('stake'),
        'seed': run.get('seed'),
        'challenge': run.get('challenge'),
        'started_at': run.get('started_at'),
        'finished_at': run.get('finished_at'),
        'final_ante': run.get('final_ante'),
        'final_round': run.get('final_round'),
        'best_hand_score': run.get('best_hand_score'),
        'money': run.get('final_money'),
        'blind': run.get('blind_name'),
        'endless': text_of(run.get('endless_reached')),
        'node_count': len(run.get('nodes') or []),
    }


def node_rows(run):
    rows = []
    for node in run.get('nodes') or []:
        shop = node.get('shop') or {}
        items = shop.get('items') or []
        bought = [i.get('name') for i in items if i.get('kind') == 'buy']
        used = [i.get('name') for i in items if i.get('kind') == 'use']
        gained = []
        for item in items:
            for got in item.get('gained') or []:
                gained.append(got.get('name'))
        hands = node.get('hands') or []
        rows.append({
            'run_id': run.get('id'),
            'node': node.get('label'),
            'ante': node.get('ante'),
            'slot': node.get('slot'),
            'blind': node.get('blind_name'),
            'chips': node.get('chips'),
            'money': node.get('dollars'),
            'hands_left': node.get('hands_left'),
            'discards_left': node.get('discards_left'),
            'hands_played': ' / '.join(
                '%s x%s' % (h.get('key'), h.get('count')) for h in hands),
            'shop_packs': shop.get('packs'),
            'shop_bought': shop.get('purchased'),
            'shop_rerolls': shop.get('rerolls'),
            'shop_vouchers': ' / '.join(shop.get('vouchers') or []),
            'bought': ' / '.join(bought),
            'used': ' / '.join(used),
            'gained': ' / '.join(gained),
            'at': node.get('at'),
        })
    return rows


# ---------------------------------------------------------------------------- main


def find_default_dir():
    appdata = os.environ.get('APPDATA')
    if appdata:
        return os.path.join(appdata, 'Balatro', 'comfort-run-history')
    return None


def load_run(data_dir, entry):
    run_id = int(entry['id'])
    if entry.get('storage') != 2:
        return load_lua(os.path.join(data_dir, 'runs', '%s.lua' % run_id))
    folder = os.path.join(data_dir, 'runs', str(run_id))
    report = load_lua(os.path.join(folder, 'report.data'))
    nodes = []
    for node in report.get('nodes') or []:
        name = node['file']
        if os.path.basename(name) != name:
            raise ValueError('invalid blind file name')
        nodes.append(load_lua(os.path.join(folder, 'blinds', name)))
    report['nodes'] = nodes
    return report


def main(argv):
    data_dir = argv[1] if len(argv) > 1 else find_default_dir()
    if not data_dir:
        print('give the comfort-run-history directory as the first argument')
        return 2
    if not os.path.isdir(data_dir):
        print('not a directory: %s' % data_dir)
        return 2

    out_dir = argv[2] if len(argv) > 2 else os.path.join(data_dir, 'export')
    os.makedirs(out_dir, exist_ok=True)

    index_path = os.path.join(data_dir, 'index.data')
    if not os.path.exists(index_path):
        index_path = os.path.join(data_dir, 'index.lua')
    if not os.path.exists(index_path):
        print('no archive index in %s' % data_dir)
        return 2

    index = load_lua(index_path)
    entries = index.get('runs') if isinstance(index, dict) else []
    entries = entries or []

    runs = []
    skipped = 0
    for entry in entries:
        run_id = entry.get('id')
        try:
            runs.append(load_run(data_dir, entry))
            continue
        except (OSError, KeyError, ValueError) as exc:
            print('warn: run %s unreadable (%s), using summary' % (run_id, exc))
        runs.append(entry)
        skipped += 1

    runs_json = os.path.join(out_dir, 'runs.json')
    with open(runs_json, 'w', encoding='utf-8') as fh:
        json.dump(runs, fh, ensure_ascii=False, indent=2)

    runs_csv = os.path.join(out_dir, 'runs.csv')
    rows = [run_row(r) for r in runs]
    if rows:
        with open(runs_csv, 'w', encoding='utf-8-sig', newline='') as fh:
            writer = csv.DictWriter(fh, fieldnames=list(rows[0].keys()))
            writer.writeheader()
            writer.writerows(rows)

    nodes_csv = os.path.join(out_dir, 'nodes.csv')
    node_all = []
    for r in runs:
        node_all.extend(node_rows(r))
    if node_all:
        with open(nodes_csv, 'w', encoding='utf-8-sig', newline='') as fh:
            writer = csv.DictWriter(fh, fieldnames=list(node_all[0].keys()))
            writer.writeheader()
            writer.writerows(node_all)

    print('runs      %d (%d from summary only)' % (len(runs), skipped))
    print('nodes     %d' % len(node_all))
    print('written to %s' % out_dir)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
