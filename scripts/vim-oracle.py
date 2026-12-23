#!/usr/bin/env python3
"""Asks a real Neovim what a run of keys does to a draft, so the prompt box's vim can be held to it.

The box's engine (TailscodeCore/Sources/TailscodeCore/Vim) is meant to be indistinguishable from
Neovim on everything it knows. This drives `nvim --embed` over msgpack-rpc, thousands of cases a
second, and either compares it with the engine or writes the fixture the unit test replays.

  scripts/vim-oracle.py fuzz [--seed N] [--cases N]    compare with the engine, shrink what differs
  scripts/vim-oracle.py ask TEXT CURSOR KEYS ...       what Neovim does with some runs of keys
  scripts/vim-oracle.py fixture PATH [--cases N]       write a fixture both sides agree on

Needs nvim and python-msgpack. The engine side is built on the fly from the Vim folder alone.
"""

import argparse
import collections
import json
import os
import random
import re
import select
import subprocess
import sys
import tempfile
import threading
import time

import msgpack

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENGINE = os.path.join(ROOT, "TailscodeCore/Sources/TailscodeCore/Vim")
DRIVER = os.path.join(ROOT, "scripts/lib/vim-oracle-driver.swift")
SURROUND = os.path.expanduser("~/.local/share/nvim/lazy/vim-surround")

LUA = r"""
Oracle = { clip = nil }
local function take(lines, kind) Oracle.clip = { lines, kind } end
local function give() return Oracle.clip or { { '' }, 'v' } end
vim.g.clipboard = {
  name = 'oracle',
  copy = { ['+'] = take, ['*'] = take },
  paste = { ['+'] = give, ['*'] = give },
}
vim.o.clipboard = 'unnamedplus'
vim.o.shiftwidth = 4
vim.o.expandtab = true
vim.o.ignorecase = true
vim.o.smartcase = true
vim.o.textwidth = 99999
vim.o.comments = ''
vim.o.copyindent = true
vim.o.smarttab = false
vim.o.cpoptions = vim.o.cpoptions .. '%M'
vim.o.backspace = 'indent,eol,nostop'
vim.o.whichwrap = 'b,s,[,]'
vim.o.swapfile = false
vim.o.lines = 70
vim.o.cmdheight = 10
vim.o.more = false
vim.o.columns = 400
vim.o.belloff = 'all'
vim.o.showmode = false
vim.o.showcmd = false
vim.o.ruler = false
vim.o.timeout = false
vim.o.ttimeout = false
vim.o.shortmess = vim.o.shortmess .. 'sSWAI'
for _, name in ipairs({ 'an', 'in' }) do pcall(vim.keymap.del, { 'x', 'o' }, name) end
vim.keymap.set({ 'n', 'x', 'o', 'i', 'c' }, '<F12>', '<Cmd>lua Oracle.record()<CR>')
vim.keymap.set({ 'n', 'x', 'o', 'i', 'c' }, '<F11>', '<Cmd>lua Oracle.next()<CR>')

function Oracle.record()
  if Oracle.seen then return end
  local at = vim.api.nvim_win_get_cursor(0)
  local other = vim.fn.getpos('v')
  Oracle.seen = {
    lines = vim.api.nvim_buf_get_lines(0, 0, -1, false),
    at = { at[1] - 1, at[2] },
    other = { other[2] - 1, other[3] - 1 },
    mode = vim.api.nvim_get_mode().mode,
    clip = Oracle.clip,
  }
end

function Oracle.prepare(case)
  local old = vim.api.nvim_get_current_buf()
  vim.o.clipboard = ''
  vim.cmd('normal! vy')
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_win_set_buf(0, buf)
  pcall(vim.api.nvim_buf_delete, old, { force = true })
  vim.bo.undolevels = -1
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'ab' })
  vim.cmd('normal! i')
  vim.cmd('normal! x')
  vim.o.clipboard = 'unnamedplus'
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, case.lines)
  if #case.lines == 1 and case.lines[1] == '' then vim.cmd('silent %delete _') end
  vim.bo.undolevels = 1000
  for name in ('abcdefgh0'):gmatch('.') do vim.fn.setreg(name, {}) end
  Oracle.clip = case.clip and { case.clip, '' } or nil
  vim.fn.setreg('/', '')
  vim.fn.setcharsearch({ char = '' })
  vim.api.nvim_win_set_cursor(0, { case.at[1] + 1, case.at[2] })
  Oracle.seen = nil
end

-- The cases are typed one after another by Neovim itself, through its own main loop, so every
-- rule that only runs between two real keystrokes runs here too.
function Oracle.next()
  if Oracle.index > 0 then vim.rpcnotify(Oracle.channel, 'seen', Oracle.seen or { failed = true }) end
  Oracle.index = Oracle.index + 1
  local case = Oracle.cases[Oracle.index]
  if not case then
    vim.rpcnotify(Oracle.channel, 'done')
    return
  end
  Oracle.prepare(case)
  vim.api.nvim_input(case.keys .. '<Ignore><F12><C-\\><C-n><F11>')
end

function Oracle.runAll(channel, cases)
  Oracle.channel, Oracle.cases, Oracle.index = channel, cases, 0
  Oracle.next()
end
"""


class Neovim:
    def __init__(self):
        self.stops = 0
        self.start()

    def start(self):
        self.process = subprocess.Popen(
            ["nvim", "--embed", "--headless", "-u", "NONE", "-i", "NONE", "-n"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0)
        self.unpacker = msgpack.Unpacker(raw=False, strict_map_key=False, unicode_errors="surrogateescape")
        self.serial = 0
        self.call("nvim_command", f"set runtimepath+={SURROUND}")
        self.call("nvim_command", f"source {SURROUND}/plugin/surround.vim")
        self.call("nvim_exec_lua", LUA, [])
        self.channel = self.call("nvim_get_api_info")[0]

    def call(self, method, *args):
        self.serial += 1
        words = msgpack.packb([0, self.serial, method, list(args)])
        while words:
            words = words[self.process.stdin.write(words):]
        while True:
            message = self.read()
            if message[0] == 1 and message[1] == self.serial:
                if message[2]:
                    raise RuntimeError(message[2])
                return message[3]

    def read(self, patience=1.5):
        while True:
            for message in self.unpacker:
                return message
            if not select.select([self.process.stdout], [], [], patience)[0]:
                raise TimeoutError("nvim went quiet")
            chunk = os.read(self.process.stdout.fileno(), 1 << 20)
            if not chunk:
                raise RuntimeError("nvim is gone")
            self.unpacker.feed(chunk)

    def run(self, cases):
        """Types the cases one after another. One that leaves Neovim waiting is named and passed over."""
        out = []
        while len(out) < len(cases):
            try:
                self.call("nvim_exec_lua", "Oracle.runAll(...)", [self.channel, [prepare(case) for case in cases[len(out):]]])
                while True:
                    message = self.read()
                    if message[:2] == [2, "done"]:
                        break
                    if message[:2] == [2, "seen"]:
                        out.append(settle(message[2][0]))
            except (TimeoutError, RuntimeError) as stop:
                case = cases[len(out)]
                self.stops += 1
                if self.stops <= 3:
                    print(stop, "after", "".join(case["k"]), "on", repr(case["t"]))
                self.close()
                self.start()
                out.append({"failed": "quiet"})
        return out

    def close(self):
        self.process.kill()
        self.process.wait()


def clusters(words):
    """The characters a person would count, near enough for the drafts used here."""
    out = []
    for character in words:
        code = ord(character)
        joins = 0x300 <= code <= 0x36F or 0xFE00 <= code <= 0xFE0F or 0x1F3FB <= code <= 0x1F3FF or code == 0x200D
        if out and (joins or out[-1].endswith("\u200d")):
            out[-1] += character
        else:
            out.append(character)
    return out


def to_bytes(words, count):
    return len("".join(clusters(words)[:count]).encode(errors="surrogateescape"))


def to_count(words, size):
    count = 0
    used = 0
    for cluster in clusters(words):
        if used >= size:
            break
        used += len(cluster.encode(errors="surrogateescape"))
        count += 1
    return count


def prepare(case):
    lines = case["t"].split("\n")
    left = case["c"]
    for number, line in enumerate(lines):
        if left <= len(clusters(line)):
            break
        left -= len(clusters(line)) + 1
    asked = {"lines": lines, "at": [number, to_bytes(lines[number], left)], "keys": "".join(case["k"])}
    if case.get("clip") is not None:
        asked["clip"] = case["clip"].split("\n")
    return asked


MODES = {"n": "normal", "v": "visual", "V": "visualLine", "i": "insert", "R": "replace", "c": "normal"}


def settle(seen):
    if "failed" in seen:
        return {"failed": seen["failed"]}
    lines = seen["lines"]

    def offset(place):
        line, size = place
        return sum(len(clusters(each)) + 1 for each in lines[:line]) + to_count(lines[line], size)

    mode = MODES.get(seen["mode"][0], seen["mode"])
    out = {"t": "\n".join(lines), "c": offset(seen["at"]), "m": mode}
    if mode in ("visual", "visualLine"):
        out["v"] = offset(seen["other"])
    out["clip"] = "\n".join(seen["clip"][0]) if seen.get("clip") else ""
    return out


class Engine:
    """The box's engine behind a pipe, built from its own folder so a change is tested in seconds."""

    def __init__(self, keep=None, built=False):
        self.folder = keep or tempfile.mkdtemp(prefix="vim-oracle-")
        self.binary = os.path.join(self.folder, "engine")
        self.process = None
        self.stops = 0
        self.lines = collections.deque()
        self.rest = b""
        if not built:
            self.build()

    def build(self):
        sources = [os.path.join(ENGINE, name) for name in sorted(os.listdir(ENGINE)) if name.endswith(".swift")]
        main = os.path.join(self.folder, "main.swift")
        with open(DRIVER) as source, open(main, "w") as copy:
            copy.write(source.read())
        built = subprocess.run(
            ["swiftc", "-swift-version", "6", *(["-Onone"] if os.environ.get("VIM_ORACLE_DEBUG") else ["-O", "-wmo"]), "-module-name", "VimOracle", "-o", self.binary]
            + sources + [main], capture_output=True, text=True)
        if built.returncode:
            sys.exit(built.stdout + built.stderr)

    def line(self):
        """The next answer, or nothing once the engine has ended or has not answered in five seconds."""
        pipe = self.process.stdout.fileno()
        while not self.lines:
            if not select.select([pipe], [], [], 5)[0]:
                self.process.kill()
            chunk = os.read(pipe, 1 << 20)
            if not chunk:
                return None
            *whole_lines, self.rest = (self.rest + chunk).split(b"\n")
            self.lines.extend(whole_lines)
        return self.lines.popleft()

    def run(self, cases):
        """Runs the cases in one long-lived process, and starts another past a case that ends it."""
        out = []
        while len(out) < len(cases):
            if self.process is None:
                self.rest = b""
                self.process = subprocess.Popen(
                    [self.binary], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, bufsize=0)
            left = cases[len(out):]
            fed = "".join(json.dumps({key: case[key] for key in ("t", "c", "k", "clip") if key in case}) + "\n" for case in left)
            feeder = threading.Thread(target=self.feed, args=(fed.encode(),), daemon=True)
            feeder.start()
            for _ in left:
                line = self.line()
                if line is None:
                    break
                out.append(json.loads(line))
            else:
                break
            told = [line for line in self.process.stderr.read().decode().splitlines() if "Fatal" in line or ".swift:" in line]
            self.stops += 1
            if self.stops <= 3:
                print("engine stopped at", "".join(cases[len(out)]["k"]), "on", repr(cases[len(out)]["t"]), cases[len(out)]["c"], *told[:4])
            self.process.wait()
            self.process = None
            out.append({"crashed": True})
        return out

    def feed(self, words):
        """Hands the engine its cases, past Python's own buffer, which would complain once it has ended."""
        pipe = self.process.stdin.fileno()
        try:
            while words:
                words = words[os.write(pipe, words[:1 << 16]):]
        except OSError:
            pass


DRAFTS = [
    "hello big world",
    "one two three\nfour five six\nseven eight nine",
    "fix the (broken) test in \"main.swift\" and 'run it' again",
    "a.b(c, d) + e[f]\n\n  indented line here\n    deeper still\nback",
    "",
    "x",
    "\n\nword\n\n",
    "first. Second one! Third? (Fourth.) End\nNew line. More",
    "    four spaces\n  two spaces\nnone\n",
    "if (a) {\n    call(b, [c, d]);\n    more\n}\ntail",
    "alpha   beta\t gamma\nwords-with-dashes under_scores CamelCase",
    "say `code here` and \"quoted words\" then 'single'",
    "para one line one\npara one line two\n\npara two line one\npara two line two\n\n\nlast para",
    "naïve café über straße\nпривет мир 日本語 テスト ひらがな",
    "ship it 🚀 now 👍🏽 ok\nnext",
    "trailing spaces   \n   \nnext line  ",
    "nested ((a) (b (c))) and {x {y} z} <a <b> c>",
    "foo foo bar foo\nFoo barfoo foobar\nbar foo",
    "<div><p class=\"x\">text <b>bold</b></p></div>\n<br/> after",
    "1. first item\n2. second item\n\n- bullet\n- another",
    "a\nb\nc\nd\ne\nf\ng",
    "one,two;three:four",
    "  \n\t\n x",
    "it's \"a \\\"nested\\\" quote\" ok \"b\"",
]

TARGETS = list("aeiotns (),.\"")


class Writer:
    """Writes runs of keys that end somewhere definite, each command whole.

    Neovim reads one key ahead for its own mappings, and a command that fails throws that key away
    when it was mapped, `Y` for one. `<Ignore>` stands between the two so no key is read early.
    """

    def __init__(self, rng, surround=False):
        self.rng = rng
        self.surround = surround

    def pick(self, *choices):
        return self.rng.choice(choices)

    def count(self, chance=0.2):
        return list(str(self.rng.choice([2, 2, 3, 3, 4, 5, 10]))) if self.rng.random() < chance else []

    def motion(self):
        roll = self.rng.random()
        if roll < 0.62:
            return [self.rng.choice(list("hjklwWbBeE0^$+-_G{}()%;,|HML") + ["<BS>", " ", "w", "b", "e", "$", "j", "k"])]
        if roll < 0.74:
            return ["g", self.rng.choice("geE_0^$")]
        if roll < 0.94:
            target = self.rng.choice(TARGETS)
            return [self.rng.choice("fFtT"), target, "<Ignore>"]
        if roll < 0.97:
            return ["/"] + list(self.rng.choice(["foo", "e", "one", "Foo", "zz", "("])) + ["<CR>"]
        return [self.rng.choice("*#nN")]

    def counted(self, motion, chance=0.2):
        return self.count(chance) + motion

    def object(self):
        return [self.rng.choice("ia"), self.rng.choice(list("wwwWsp()b{}B[]>\"'`t") + ["<lt>"])]

    def words(self):
        return list(self.rng.choice(["hi", "new words", "x", "a(b)", "", "é", "one. two"]))

    def typing(self):
        keys = self.words()
        roll = self.rng.random()
        if roll < 0.12:
            keys += ["<BS>"] * self.rng.randint(1, 2)
        elif roll < 0.18:
            keys += [self.pick("<C-w>", "<C-u>", "<C-h>")]
        elif roll < 0.26:
            keys += ["<C-o>"] + self.borrowed() + self.words()
        elif roll < 0.3:
            keys += ["<C-r>", self.pick("+", "a", "0")] + self.words()
        elif roll < 0.42:
            keys += self.arrows(bool(keys)) + self.words() + (["<BS>"] * self.rng.randint(1, 4) + self.words() if self.rng.random() < 0.5 else [])
        return keys

    def arrows(self, after_words):
        """The caret moved while typing, which ends one run of it and begins another. Up and down go on
        to an end of the line, because the column they land on is the text view's affair."""
        keys = [["<Left>"], ["<Left>"], ["<Right>"], ["<Right>"], ["<Home>"], ["<End>"], ["<Del>"]]
        lines = [[self.pick("<Up>", "<Down>"), self.pick("<Home>", "<End>")]] * 2 * after_words
        return [key for _ in range(self.rng.randint(1, 3)) for key in self.rng.choice(keys + lines)]

    def borrowed(self):
        return self.rng.choice([["w"], ["b"], ["0"], ["$"], ["x"], ["d", "w"], ["u"], ["D"], ["p"], ["A"]])

    def register(self, chance=0.08):
        return ['"', self.pick("a", "a", "b", "A", "_", "+", "0")] if self.rng.random() < chance else []

    def operator(self):
        return self.rng.choice([["d"], ["d"], ["c"], ["y"], ["y"], [">"], ["<lt>"], ["g", "u"], ["g", "U"], ["g", "~"], ["g", "q"], ["g", "w"], ["g", "?"]])

    def finish(self, keys, op):
        return keys + self.typing() + ["<Esc>"] if op == ["c"] else keys

    def command(self):
        roll = self.rng.random()
        if roll < 0.22:
            return self.counted(self.motion())
        if roll < 0.45:
            op = self.operator()
            keys = self.register() + self.count(0.1) + op
            if self.rng.random() < 0.06:
                keys += [self.pick("v", "V")] + self.motion()
            elif self.rng.random() < 0.22:
                keys += self.count(0.1) + op[-1:]
            elif self.rng.random() < 0.4:
                keys += self.count(0.1) + self.object()
            else:
                keys += self.counted(self.motion(), 0.12)
            return self.finish(keys, op)
        if roll < 0.62:
            return self.register(0.1) + self.count() + self.pick(
                ["x"], ["X"], ["D"], ["<Ignore>", "Y"], ["p"], ["P"], ["p"], ["g", "p"], ["g", "P"], ["J"], ["g", "J"],
                ["~"], ["r", "z", "<Ignore>"], ["r", "<CR>", "<Ignore>"], ["d", "d"], ["y", "y"])
        if roll < 0.74:
            start = self.pick("i", "a", "I", "A", "o", "O", "s", "S", "C", "R")
            return self.count(0.12) + [start] + self.typing() + ["<Esc>"]
        if roll < 0.86:
            return self.visual()
        if roll < 0.94:
            return self.count(0.1) + [self.pick("u", "u", "<C-r>", ".", ".")]
        if roll < 0.96:
            return [["m", "a"], ["`", "a"], ["'", "a"], ["d", "`", "a"], ["d", "'", "a"]][self.rng.randrange(5)]
        if roll < 0.98:
            return ["g", "v"] if self.rng.random() < 0.5 else ["g", self.pick("i", "I")] + self.words() + ["<Esc>"]
        return ["<Esc>"]

    def visual(self):
        keys = [self.pick("v", "v", "V")]
        for _ in range(self.rng.randint(0, 3)):
            if self.rng.random() < 0.07:
                keys += [self.pick("o", "v", "V")]
            else:
                keys += self.count(0.12) + self.object() if self.rng.random() < 0.3 else self.counted(self.motion(), 0.12)
        end = self.rng.random()
        if end < 0.12:
            return keys
        op = self.rng.choice(["d", "x", "y", "c", "s", "u", "U", "~", ">", "<lt>", "J", "p", "P", "r", "D", "Y", "C", "X", "I", "A", "gJ", "gu", "gq", "<Esc>", "g?", "R"])
        if op == "r":
            return keys + ["r", "z", "<Ignore>"]
        if op == "Y":
            return keys + ["<Ignore>", "Y"]
        if op in ("c", "s", "C", "R", "I", "A"):
            return keys + [op] + self.typing() + ["<Esc>"]
        if op in ("d", "y", "p") and self.rng.random() < 0.15:
            keys += ['"', self.pick("a", "_")]
        if op in (">", "<lt>") and self.rng.random() < 0.2:
            keys += ["2"]
        return keys + (list(op) if op.startswith("g") else [op])

    def pair(self):
        """One surround command."""
        marks = self.pick(")", "(", "]", "[", "}", "{", '"', "'", "`", "b", "B", "*", "_")
        tag = self.pick(["<lt>"], ["t"]) + self.pick(list("em>"), list("b>"), list("a x=1>"))
        put = tag if self.rng.random() < 0.15 else [marks]
        target = self.pick(")", "(", "]", "[", "}", "{", '"', "'", "`", "b", "B", "t", ",")
        roll = self.rng.random()
        if roll < 0.3:
            return ["d", "s", target]
        if roll < 0.55:
            return ["c", "s", target] + put
        if roll < 0.8:
            over = self.pick(["i", "w"], ["i", "W"], ["w"], ["e"], ["$"], ["i", "("], ["2", "w"])
            return ["y", "s"] + over + ([")"] if over == ["i", "("] and put[0] in "[]`'" else put)
        if roll < 0.88:
            return ["y", "s", "s"] + put
        return [self.pick("v", "V")] + self.pick(["e"], ["i", "w"], ["w"], ["$"], ["j"], []) + ["S"] + put

    def case(self):
        text = self.rng.choice(DRAFTS)
        size = len(clusters(text))
        clip = self.rng.choice([None, None, None, "clip", "two\nlines", "whole line\n"])
        parts = []
        for _ in range(self.rng.randint(1, 5)):
            part = self.pair() if self.surround and self.rng.random() < 0.6 else self.command()
            if part[:1] and part[0] in "vV" and "A" in part and "$" in part:
                continue
            if "." in part and any(each[0] in "vV" and set(each) & set("AI") for each in parts):
                continue
            if part[:1] and part[0] in "vV" and '"' in part and "a" in part and "p" in part:
                continue
            parts.append(part)
        return whole({"t": text, "c": self.rng.randint(0, max(0, size - 1)), "clip": clip}, parts)


def whole(case, parts):
    """A case from the commands it is made of, which are kept so a failure can be cut down."""
    made = {key: value for key, value in case.items() if value is not None}
    return dict(made, parts=parts, k=[key for part in parts for key in part])


def typed(case):
    """The keys as a person would write them down."""
    return "".join(key for key in case["k"] if key != "<Ignore>")


MOVES = set("hjklwWbBeE0^$+-_G{}()%;,|HMLfFtT/*#nNmyYu`'") | {" ", "<BS>", "<C-r>", "<Esc>"}


def bare(part):
    """A command without its counts and its register."""
    keys = [key for key in part if key != "<Ignore>"]
    while keys and (keys[0].isdigit() and keys[0] != "0" or keys[0] == '"'):
        taken = 2 if keys[0] == '"' else next((at for at, key in enumerate(keys) if not key.isdigit()), len(keys))
        keys = keys[taken:]
    return keys


def edits(part):
    keys = bare(part)
    if not keys:
        return False
    if keys[0] == "g":
        return len(keys) > 1 and keys[1] not in "geE_0^$v"
    if keys[0] in "vV":
        return bool(set(keys) & set("csCSRIA")) or keys[-1] not in ("y", "Y", "<Esc>")
    return keys[0] not in MOVES


def trimmed(words):
    return [line.rstrip() for line in words.split("\n")]


def by_design(case, theirs, ours):
    """Why the box means to part from Neovim here, or how Neovim trips over itself; nothing if neither."""
    keys = case["k"]
    if ours.get("bare") and (theirs["t"] == ours["t"] or set(keys) & set("pP.")):
        return "an empty draft has nothing to take, where Neovim takes its one empty line"
    if ours.get("emptied"):
        return "a command that found nothing leaves the clipboard alone, where Neovim empties it"
    if ours.get("unturned"):
        return "a case operator given no characters turns none, where Neovim's turns the line it is at the front of"
    if ours.get("stray"):
        return "a key that is the app's own, a count before `V` that goes by the case before, or `v$` repeated, where Neovim's column overflows"
    if ours.get("lined"):
        return "`<C-r>` types a register of lines where the caret is, as Vim does, where Neovim puts whole lines above"
    if ours["vain"] and "." in keys:
        return "a Delete that found nothing is no part of what `.` types again"
    if ours["repeated"] and theirs["t"] == ours["t"] and not theirs["clip"]:
        return "a repeated command that found nothing leaves the clipboard alone too"
    if ours.get("wraps") and not any(part[:1] and part[0] in "vV" and "S" in part for part in case["parts"]):
        return "a surround given words to type instead of a pair"
    if ours["hollow"]:
        return "nothing goes in a pair as it is, where the plugin takes a line break or a neighbour along"
    if ours["surrounds"] and trimmed(theirs["t"]) == trimmed(ours["t"]):
        return "the plugin indents empty lines too"
    if ours["surrounds"] and set(keys) & {'"', "<C-r>"} and "0" in keys:
        return "the plugin leaves its own words in register 0"
    if ours["surrounds"] and "." in keys:
        return "`.` repeats a surround here, which takes another plugin there"
    if ours["surrounds"] and ["g", "v"] in case["parts"]:
        return "the plugin selects things of its own, which `gv` then brings back"
    if trimmed(theirs["t"]) == trimmed(ours["t"]) and any(set(part) & set("oO") and set(part) & {"<BS>", "<C-h>", "<C-w>", "<C-u>"} for part in case["parts"]):
        return "blanks a Backspace went into on a line nobody typed on"
    if "R" in keys and "r" in keys and set(keys) & {"<BS>", "<C-h>", "<C-w>", "<C-u>"}:
        return "Neovim puts back what an earlier `r` typed over once `R` has gone back past its own"
    if "\r" in theirs["t"] + theirs["clip"] or any(0xD800 <= ord(character) <= 0xDFFF for character in theirs["t"]):
        return "Neovim cut a character in half, or typed a carriage return"
    if "\t" in ours["t"] and re.sub(r"[ \t]+", " ", ours["t"]) == re.sub(r"[ \t]+", " ", theirs["t"]):
        return "Neovim and the plugin respell tabs they move past"
    if not (case["t"] + "".join(keys) + case.get("clip", "")).isascii() and (set(keys) & set("uU~") or "g" in keys and set(keys) & set("iv")):
        return "Neovim remembers a column in bytes, which is another letter on another line"
    if ours["joined"] and ("g" in keys or set(keys) & set("`'")):
        return "Neovim carries a mark along when its line is joined to another"
    if any("$" in part and "g" in part and any(key.isdigit() for key in part) for part in case["parts"]):
        return "Neovim's `g$` with a count is a rule about its window"
    if any(part[:1] and part[0] in "vV" and "A" in part for part in case["parts"]) and "\n" in case["t"] + theirs["t"]:
        return "`A` over lines goes by a column Neovim left behind"
    return "a change that changed nothing is no step for `u`, and Neovim makes one of it" if idles(case, ours) else None


def idles(case, ours):
    """Whether something was undone after a change that left the text as it was."""
    at = 0
    selects = False
    first = None
    for part in case["parts"]:
        selects = selects or part[:1] and part[0] in "vV"
        if first is None and (selects or edits(part)):
            first = next((index for index in ours["still"] if at <= index < at + len(part)), None)
        at += len(part)
    return first is not None and any(index > first for index in ours["undid"])


def differs(case, theirs, ours):
    """What the two disagree on, or nothing."""
    if "failed" in theirs:
        return None
    if "crashed" in ours:
        return "crash"
    for key, name in (("t", "text"), ("m", "mode"), ("c", "caret"), ("v", "anchor"), ("clip", "clipboard")):
        if theirs.get(key) != ours.get(key):
            return "design" if by_design(case, theirs, ours) else name
    return None


def compare(neovim, engine, cases):
    return [(case, theirs, ours, differs(case, theirs, ours))
            for case, theirs, ours in zip(cases, neovim.run(cases), engine.run(cases))]


def weight(case):
    return len(case["k"]) + len(case["t"]) + ("clip" in case)


def shrink(neovim, engine, case, kind):
    """The least of a case that still differs: fewer commands, fewer counts, fewer lines."""
    best = case
    improved = True
    while improved:
        improved = False
        tries = []
        parts = best["parts"]
        for index in range(len(parts)):
            tries.append(whole(best, parts[:index] + parts[index + 1:]))
        if "clip" in best:
            tries.append(whole(dict(best, clip=None), parts))
        lines = best["t"].split("\n")
        for index in range(len(lines)):
            rest = "\n".join(lines[:index] + lines[index + 1:])
            before = sum(len(clusters(line)) + 1 for line in lines[:index])
            size = len(clusters(lines[index])) + 1
            for caret in {best["c"], max(0, best["c"] - size)}:
                if caret <= len(clusters(rest)) and (caret == best["c"]) == (best["c"] < before + size):
                    tries.append(whole(dict(best, t=rest, c=caret), parts))
        for index, part in enumerate(parts):
            for at, key in enumerate(part):
                if key.isdigit():
                    tries.append(whole(best, parts[:index] + [part[:at] + part[at + 1:]] + parts[index + 1:]))
        tries = [each for each in tries if each["k"] and weight(each) < weight(best)]
        for found in compare(neovim, engine, tries):
            if found[3] == kind:
                best = found[0]
                improved = True
                break
    return best


def tag(case):
    return re.sub(r"\d+", "#", typed(case))


def show(case, theirs, ours, kind):
    print(f"{kind}: {typed(case)!r}  on {case['t']!r} at {case['c']}" + (f" clip {case['clip']!r}" if "clip" in case else ""))
    print(f"   nvim {json.dumps(theirs, ensure_ascii=False)}")
    print(f"   ours {json.dumps(ours, ensure_ascii=False)}")


def fuzz(args):
    neovim = Neovim()
    engine = Engine(args.keep, args.built)
    rng = random.Random(args.seed)
    writer = Writer(rng, args.surround)
    seen = {}
    total = wrong = meant = 0
    until = time.monotonic() + args.seconds
    while total < args.cases and time.monotonic() < until:
        cases = [writer.case() for _ in range(min(2000, args.cases - total))]
        for case, theirs, ours, kind in compare(neovim, engine, cases):
            total += 1
            if kind == "design":
                meant += 1
                continue
            if not kind:
                continue
            wrong += 1
            if len(seen) >= args.show or time.monotonic() > until:
                continue
            small = shrink(neovim, engine, case, kind)
            name = tag(small)
            if name in seen:
                continue
            seen[name] = small
            again = compare(neovim, engine, [small])[0]
            if again[3] and again[3] != "design":
                show(*again)
            else:
                print("only among others:")
                show(case, theirs, ours, kind)
    neovim.close()
    print(f"{total - wrong - meant} of {total} agree, {meant} part by design, {wrong} differ "
          f"({100 * (total - wrong) / max(1, total):.3f}% right), seed {args.seed}")
    return 1 if wrong else 0


def split_keys(words):
    return re.findall(r"<[A-Za-z][A-Za-z-]*>|.", words, re.S)


def ask(args):
    neovim = Neovim()
    asked = [args.asked[index:index + 3] for index in range(0, len(args.asked), 3)]
    cases = []
    for text, cursor, keys in asked:
        case = {"t": text.replace("\\n", "\n").replace("\\t", "\t"), "c": int(cursor), "k": split_keys(keys)}
        if args.clip is not None:
            case["clip"] = args.clip.replace("\\n", "\n")
        cases.append(case)
    for (text, cursor, keys), seen in zip(asked, neovim.run(cases)):
        print(f"{text + ' @' + cursor + ' ' + keys:44}", json.dumps(seen, ensure_ascii=False))
    neovim.close()


def fixture(args):
    """Cases both sides agree on, evenly drawn from every kind of command."""
    neovim = Neovim()
    engine = Engine(args.keep, args.built)
    rows = []
    for surround in (False, True):
        writer = Writer(random.Random(args.seed), surround)
        share = args.cases // 4 if surround else args.cases - args.cases // 4
        cases = [writer.case() for _ in range(share)]
        for case, theirs, _, kind in compare(neovim, engine, cases):
            if kind or "failed" in theirs:
                continue
            row = {"t": case["t"], "c": case["c"], "k": typed(case), "r": [theirs["t"], theirs["c"], theirs["m"], theirs["clip"]]}
            if "clip" in case:
                row["clip"] = case["clip"]
            if "v" in theirs:
                row["r"].append(theirs["v"])
            rows.append(json.dumps(row, ensure_ascii=False, separators=(",", ":")))
    neovim.close()
    with open(args.path, "w") as out:
        out.write("\n".join(rows) + "\n")
    print(f"{len(rows)} cases in {args.path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--keep", help="build the engine in this folder instead of a temporary one")
    parser.add_argument("--built", action="store_true", help="use the engine an earlier run left in the kept folder")
    commands = parser.add_subparsers(dest="command", required=True)
    one = commands.add_parser("fuzz")
    one.add_argument("--seed", type=int, default=1)
    one.add_argument("--cases", type=int, default=20000)
    one.add_argument("--show", type=int, default=12)
    one.add_argument("--seconds", type=float, default=50)
    one.add_argument("--surround", action="store_true")
    two = commands.add_parser("ask")
    two.add_argument("asked", nargs="+", metavar="TEXT CURSOR KEYS")
    two.add_argument("--clip")
    three = commands.add_parser("fixture")
    three.add_argument("path")
    three.add_argument("--seed", type=int, default=7)
    three.add_argument("--cases", type=int, default=3000)
    args = parser.parse_args()
    sys.stdout.reconfigure(errors="backslashreplace")
    sys.exit({"fuzz": fuzz, "ask": ask, "fixture": fixture}[args.command](args))


if __name__ == "__main__":
    main()
