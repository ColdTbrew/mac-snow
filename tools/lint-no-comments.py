#!/usr/bin/env python3

import argparse
from io import BytesIO, StringIO
import os
from pathlib import Path
import re
import subprocess
import sys
import tokenize


ROOT = Path(__file__).resolve().parents[1]
HOOK = Path(".githooks/pre-commit")
EXCLUDED = {".git", "build", "node_modules", "vendor", "vendors", "vendored",
            "third-party", "third_party", "thirdparty", "external"}


class Lexer:
    def __init__(self, source):
        self.source = source
        self.comments = []

    def line_end(self, start):
        end = self.source.find("\n", start)
        return len(self.source) if end == -1 else end

    def line_comment(self, start):
        end = self.line_end(start)
        self.comments.append((start, end))
        return end

    def block_comment(self, start, nested=False):
        depth = 1
        i = start + 2
        while i < len(self.source) and depth:
            if self.source.startswith("*/", i):
                depth -= 1
                i += 2
            elif nested and self.source.startswith("/*", i):
                depth += 1
                i += 2
            else:
                i += 1
        self.comments.append((start, i))
        return i


class SwiftLexer(Lexer):
    literal_start = re.compile(r'(#*)("""|")|(#+)/')

    def code(self, i=0, interpolation=False):
        source = self.source
        while i < len(source):
            if source.startswith("//", i):
                i = self.line_comment(i)
            elif source.startswith("/*", i):
                i = self.block_comment(i, nested=True)
            elif literal := self.literal_start.match(source, i):
                if literal[3]:
                    i = self.literal(literal.end(), "/", literal[3])
                else:
                    i = self.literal(literal.end(), literal[2], literal[1])
            elif interpolation and source[i] == "(":
                i = self.code(i + 1, interpolation=True)
            elif interpolation and source[i] == ")":
                return i + 1
            else:
                i += 1
        return i

    def literal(self, i, quote, hashes):
        source = self.source
        end = quote + hashes
        escape = "\\" + hashes
        in_class = False
        while i < len(source):
            if source.startswith(escape, i):
                i += len(escape)
                if source.startswith("(", i):
                    i = self.code(i + 1, interpolation=True)
                else:
                    i += 1
            elif not in_class and source.startswith(end, i):
                return i + len(end)
            else:
                if quote == "/" and source[i] in "[]":
                    in_class = source[i] == "["
                i += 1
        return i


class JavaScriptLexer(Lexer):
    word = re.compile(r"[\w$]+")
    line_break = re.compile(r"[\r\n\u2028\u2029]")
    control_heads = {"catch", "for", "if", "switch", "while", "with"}
    expression_prefixes = {"await", "case", "delete", "in", "instanceof",
                           "new", "return", "throw", "typeof", "void", "yield"}
    block_prefixes = {"catch", "do", "else", "finally", "try"}

    def line_end(self, start):
        match = self.line_break.search(self.source, start)
        return match.start() if match else len(self.source)

    def code(self, i=0, template_expression=False):
        source = self.source
        parens = []
        braces = []
        headers = []
        function_body = None
        allows_regex = True
        statement = not template_expression
        previous = ""
        while i < len(source):
            char = source[i]
            if char.isspace():
                i += 1
                continue
            if (source.startswith(("//", "<!--"), i) or
                    (source.startswith("-->", i) and not re.split(self.line_break, source[:i])[-1].strip())):
                i = self.line_comment(i)
                continue
            if source.startswith("/*", i):
                i = self.block_comment(i)
                continue
            body_is_declaration = function_body
            function_body = None
            if char in "'\"`":
                i = self.literal(i + 1, char)
                allows_regex = False
                statement = False
                previous = "literal"
                continue
            if char == "/" and allows_regex:
                end = self.regex_end(i + 1)
                if end is not None:
                    i = end
                    allows_regex = False
                    statement = False
                    previous = "literal"
                    continue
            if word := self.word.match(source, i):
                token = word[0]
                if previous in {".", "?."}:
                    token = "property"
                elif token == "await" and previous == "for":
                    token = "for"
                elif token in {"class", "function"} and (statement or allows_regex or previous == "async"):
                    headers.append((token, len(parens), len(braces), statement))
                allows_regex = (token in self.expression_prefixes or
                                (token == "of" and any(head == "for" for head, _ in parens)))
                statement = token in self.block_prefixes or (statement and token in {"async", "default", "export"})
                previous = token
                i = word.end()
                continue
            token = next((op for op in ("...", "=>", "++", "--", "?.")
                          if source.startswith(op, i)), char)
            depth = (len(parens), len(braces))
            header = headers[-1] if headers and headers[-1][1:3] == depth else None
            if token == "(":
                declaration = headers.pop()[3] if header and header[0] == "function" else None
                parens.append((previous, declaration))
                allows_regex = True
                statement = False
            elif token == ")":
                head, function_body = parens.pop() if parens else ("", None)
                statement = head in self.control_heads
                allows_regex = statement
            elif token == "{":
                if header and header[0] == "class":
                    body_is_declaration = headers.pop()[3]
                block = body_is_declaration is not None or statement or previous in {")", "=>"}
                ends_statement = body_is_declaration if body_is_declaration is not None else block and previous != "=>"
                braces.append(ends_statement)
                allows_regex = True
                statement = block
            elif token == "}":
                if not braces and template_expression:
                    return i + 1
                statement = braces.pop() if braces else True
                allows_regex = statement
            elif token in {"++", "--"}:
                statement = False
            else:
                if token == ":" and header and previous == header[0]:
                    headers.pop()
                allows_regex = token not in {"]", ".", "?."}
                statement = token == ";"
            previous = token
            i += len(token)
        return i

    def literal(self, i, quote):
        source = self.source
        while i < len(source):
            if source[i] == "\\":
                i += 2
            elif source[i] == quote:
                return i + 1
            elif quote == "`" and source.startswith("${", i):
                i = self.code(i + 2, template_expression=True)
            else:
                i += 1
        return i

    def regex_end(self, i):
        source = self.source
        in_class = False
        while i < len(source) and source[i] not in "\r\n\u2028\u2029":
            char = source[i]
            if char == "\\":
                if i + 1 == len(source) or source[i + 1] in "\r\n\u2028\u2029":
                    return None
                i += 2
                continue
            if char == "/" and not in_class:
                flags = self.word.match(source, i + 1)
                return flags.end() if flags else i + 1
            if char in "[]":
                in_class = char == "["
            i += 1
        return None


class ShellLexer(Lexer):
    separators = " \t\r\n;|&()<>"

    def commands(self, i=0, closing=""):
        source = self.source
        boundary = True
        heredocs = []
        while i < len(source):
            char = source[i]
            if closing and char == closing:
                return i + 1
            if char == "\\" and source.startswith("\\\n", i):
                i += 2
                continue
            if char == "#" and boundary:
                i = self.line_comment(i)
            elif char == "\n" and heredocs:
                i = self.heredoc_bodies(i + 1, heredocs)
                heredocs.clear()
                boundary = True
            elif source.startswith("$'", i):
                i = self.quoted(i + 2, "'", ansi=True)
                boundary = False
            elif char in "'\"":
                i = self.quoted(i + 1, char)
                boundary = False
            elif char == "\\":
                i += 2
                boundary = False
            elif (end := self.expansion(i)) != i:
                i = end
                boundary = False
            elif source.startswith("((", i):
                i = self.expansion_body(i + 2, "))", balance_parens=True)
                boundary = True
            elif char == "(":
                i = self.commands(i + 1, closing=")")
                boundary = True
            elif source.startswith("<<<", i):
                i += 3
                boundary = True
            elif source.startswith("<<", i):
                delimiter, strip_tabs, expand, i = self.heredoc_marker(i + 2)
                if delimiter is not None:
                    heredocs.append((delimiter, strip_tabs, expand))
                boundary = True
            else:
                boundary = char in self.separators
                i += 1
        return i

    def expansion(self, i):
        source = self.source
        if source.startswith("$((", i):
            return self.expansion_body(i + 3, "))", balance_parens=True)
        if source.startswith("$(", i):
            return self.commands(i + 2, closing=")")
        if source.startswith("${", i):
            return self.expansion_body(i + 2, "}")
        if source.startswith("$#", i):
            return i + 2
        if source.startswith("`", i):
            return self.commands(i + 1, closing="`")
        return i

    def expansion_body(self, i, closing, balance_parens=False):
        source = self.source
        while i < len(source):
            if source.startswith(closing, i):
                return i + len(closing)
            if balance_parens and source[i] == "(":
                i = self.expansion_body(i + 1, ")", balance_parens=True)
            elif source[i] in "'\"":
                i = self.quoted(i + 1, source[i])
            elif source[i] == "\\":
                i += 2
            else:
                end = self.expansion(i)
                i = end if end != i else i + 1
        return i

    def quoted(self, i, quote, ansi=False):
        source = self.source
        while i < len(source):
            if source[i] == quote:
                return i + 1
            if ansi and source[i] == "\\":
                i += 2
                continue
            if quote == '"':
                if source[i] == "\\" and source[i + 1:i + 2] in {'$', '`', '"', '\\', '\n'}:
                    i += 2
                    continue
                end = self.expansion(i)
                if end != i:
                    i = end
                    continue
            i += 1
        return i

    def heredoc_marker(self, i):
        source = self.source
        strip_tabs = source.startswith("-", i)
        i += strip_tabs
        while source[i:i + 1] in {" ", "\t"}:
            i += 1
        if source[i:i + 1] == "#":
            return None, strip_tabs, False, i
        parts = []
        expand = True
        while i < len(source) and source[i] not in self.separators:
            char = source[i]
            if char in "'\"":
                expand = False
                end = source.find(char, i + 1)
                if end == -1:
                    return None, strip_tabs, False, len(source)
                parts.append(source[i + 1:end])
                i = end + 1
            elif char == "\\" and i + 1 < len(source):
                expand = False
                parts.append(source[i + 1])
                i += 2
            else:
                parts.append(char)
                i += 1
        return ("".join(parts) if parts else None), strip_tabs, expand, i

    def heredoc_bodies(self, i, heredocs):
        source = self.source
        for delimiter, strip_tabs, expand in heredocs:
            while i < len(source):
                end = self.line_end(i)
                line = source[i:end]
                if (line.lstrip("\t") if strip_tabs else line) == delimiter:
                    i = end + 1
                    break
                if expand:
                    while i < end:
                        if source[i] == "\\" and source[i + 1:i + 2] in {'$', '`', '\\', '\n'}:
                            i += 2
                            continue
                        expansion_end = self.expansion(i)
                        i = expansion_end if expansion_end != i else i + 1
                    if i > end:
                        continue
                i = end + 1
        return i


def python_comments(source):
    line_starts = [0] + [match.end() for match in re.finditer("\n", source)]
    for token in tokenize.generate_tokens(StringIO(source).readline):
        if token.type != tokenize.COMMENT:
            continue
        line, column = token.start
        if (line, column) == (1, 0) and token.string.startswith("#!"):
            continue
        start = line_starts[line - 1] + column
        yield start, start + len(token.string)


LEXERS = {
    ".swift": (SwiftLexer, SwiftLexer.code),
    ".js": (JavaScriptLexer, JavaScriptLexer.code),
    ".sh": (ShellLexer, ShellLexer.commands),
}
CODE_TYPES = LEXERS.keys() | {".py"}


def language(path):
    if path.name == HOOK.name and path.parent.name == HOOK.parent.name:
        return ".sh"
    return path.suffix


def comment_spans(source, extension):
    if extension == ".py":
        return list(python_comments(source))
    lexer_type, scan = LEXERS[extension]
    lexer = lexer_type(source)
    if source.startswith("#!"):
        scan(lexer, lexer.line_end(0))
    else:
        scan(lexer)
    return lexer.comments


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def repo_paths(staged):
    if staged:
        names = git("diff", "--cached", "--name-only", "--diff-filter=ACMRT", "--no-renames", "-z")
    else:
        names = git("ls-files", "--cached", "--others", "--exclude-standard", "-z")
    for name in sorted(set(names.split(b"\0")) - {b""}):
        path = Path(os.fsdecode(name))
        if language(path) in CODE_TYPES and EXCLUDED.isdisjoint(part.lower() for part in path.parts[:-1]):
            yield path


def check(path, data):
    extension = language(path)
    if extension == ".py":
        encoding, _ = tokenize.detect_encoding(BytesIO(data).readline)
    else:
        encoding = "utf-8"
    source = data.decode(encoding).replace("\r\n", "\n")
    spans = comment_spans(source, extension)
    for start, _ in spans:
        line = source.count("\n", 0, start) + 1
        column = start - source.rfind("\n", 0, start)
        print(f"{path}:{line}:{column}: comment not allowed")
    return not spans


def main():
    parser = argparse.ArgumentParser(description="Reject source comments except a first-line shebang.")
    parser.add_argument("--staged", action="store_true", help="check staged Git blobs")
    parser.add_argument("paths", nargs="*", type=Path)
    args = parser.parse_args()
    if args.staged and args.paths:
        parser.error("--staged cannot be combined with explicit paths")

    ok = True
    for path in args.paths or repo_paths(args.staged):
        try:
            if language(path) not in CODE_TYPES:
                raise ValueError("unsupported file type")
            if args.staged:
                data = git("show", f":{path.as_posix()}")
            else:
                file = path if args.paths else ROOT / path
                if not args.paths and not file.exists():
                    continue
                data = file.read_bytes()
            if not check(path, data):
                ok = False
        except (OSError, ValueError, SyntaxError, tokenize.TokenError, subprocess.CalledProcessError) as error:
            print(f"{path}: {error}", file=sys.stderr)
            ok = False
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
