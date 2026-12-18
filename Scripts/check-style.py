#!/usr/bin/env python3
"""Checks the source files against the layout and spelling rules in CLAUDE.md.

Usage:
    Scripts/check-style.py              check every tracked source file
    Scripts/check-style.py FILE ...     check only these files
    Scripts/check-style.py --staged     check the files staged for the next commit, as staged

Prints one line per problem, as path:line: message. Exits with 1 if it finds any.
"""
import os
import re
import subprocess
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

TAB_WIDTH = 4
LINE_LIMIT = 120

OBJC = (".h", ".m", ".mm")
TABBED = OBJC + (".c", ".metal", ".glsl")
SPACED = (".swift",)
DOCS = (".md",)
SKIPPED_FOLDERS = ("ThirdParty/", "AMSProgressBar/")

# Lines that break a rule on purpose: how many each file may have.
KNOWN = {
    "long": {
        # Sample LDraw data and a formula table, both in comments.
        "Packages/LDrawCore/Sources/LDrawCore/LDrawUtilities.m": 2,
        "Packages/LDrawCore/Sources/LDrawCore/MatrixMath.c": 1,
    },
    "spelling": {
        # Comments that quote the LDraw file format.
        "Packages/LDrawCore/Sources/LDrawCore/LDrawColor.m": 1,
        "Packages/LDrawCore/Sources/LDrawCore/LDrawConditionalLine.m": 4,
        "Packages/LDrawCore/Sources/LDrawCore/LDrawLine.m": 4,
        "Packages/LDrawCore/Sources/LDrawCore/LDrawPart.m": 4,
        "Packages/LDrawCore/Sources/LDrawCore/LDrawQuadrilateral.m": 4,
        "Packages/LDrawCore/Sources/LDrawCore/LDrawTriangle.m": 4,
        # The CSS color names.
        "Packages/LDrawCore/Sources/LDrawCore/LPubColor.m": 7,
    },
}

BRITISH_WORDS = ("colour", "centre", "grey", "behaviour", "neighbour", "honour", "favour", "flavour", "metre",
                 "artefact", "catalogue", "dialogue")
BRITISH_IS_STEMS = ("initial", "optim", "normal", "synchron", "organ", "recogn", "serial", "custom", "minim", "maxim",
                    "visual", "capital", "categor", "general", "util", "real", "summar", "priorit", "local", "final",
                    "standard")
BRITISH = re.compile(
    "|".join(BRITISH_WORDS) + r"|\bmaths\b|analys(?:e|ed|es|ing)\b"
    + "|(?:" + "|".join(BRITISH_IS_STEMS) + r")is(?:e|ed|es|ing|ation|ations|er|ers)\b",
    re.IGNORECASE)
# Plain text to look for first, because the pattern is slow on a whole file.
BRITISH_HINTS = BRITISH_WORDS + ("maths", "analys") + tuple(stem + "is" for stem in BRITISH_IS_STEMS)
WORD = re.compile(r"[A-Za-z]+")

KEYWORD = re.compile(r"[ \t]*([A-Za-z_]\w*):(?!:)")
DECLARATION = re.compile(r"[-+]\s*\(")


def columns(line):
    """The column of each character, and of the end of the line."""
    result = []
    column = 0
    for character in line:
        result.append(column)
        column = column + TAB_WIDTH - column % TAB_WIDTH if character == "\t" else column + 1
    result.append(column)
    return result


def check_text(path, data):
    """Encoding, line endings and the end of the file. Returns the lines, or None if they cannot be read."""
    problems = []
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        return None, [(1, "encoding", "the file is not UTF-8")]
    if "\r" in text:
        problems.append((1, "endings", "the file has CRLF or CR line endings; use LF"))
        text = text.replace("\r\n", "\n").replace("\r", "\n")
    if text and not text.endswith("\n"):
        problems.append((text.count("\n") + 1, "endings", "the file does not end with a newline"))
    return text.split("\n"), problems


def check_whitespace(path, lines):
    """Trailing whitespace, indentation and line length."""
    problems = []
    tabbed = path.endswith(TABBED)
    for number, line in enumerate(lines, 1):
        if line != line.rstrip(" \t"):
            problems.append((number, "trailing", "trailing whitespace"))
        indent = line[:len(line) - len(line.lstrip(" \t"))]
        if line.strip():
            if tabbed and not re.fullmatch(r"\t* {0,3}", indent):
                problems.append((number, "indent", "indent with tabs, then at most 3 spaces"))
            elif not tabbed and "\t" in indent:
                problems.append((number, "indent", "indent with spaces, not tabs"))
        width = columns(line)[-1] if "\t" in line else len(line)
        if width > LINE_LIMIT:
            problems.append((number, "long", "the line is %d columns wide; the limit is %d" % (width, LINE_LIMIT)))
    return problems


def check_spelling(path, lines):
    """British spellings. A word in capitals is a file format keyword, and stays."""
    problems = []
    text = "\n".join(lines).lower()
    if not any(hint in text for hint in BRITISH_HINTS):
        return problems
    for number, line in enumerate(lines, 1):
        found = []
        for match in BRITISH.finditer(line):
            # Take the whole word around the match.
            word = next(w.group() for w in WORD.finditer(line) if w.start() <= match.start() < w.end())
            if not word.isupper() and word not in found:
                found.append(word)
        if found:
            problems.append((number, "spelling", "use American spelling: " + ", ".join(found)))
    return problems


def check_colons(path, lines):
    """Colons of a multi-line Objective-C call or method declaration, against the first colon."""
    problems = []
    brackets = []           # open brackets: [character, column of the first colon or None]
    in_comment = False
    declaration = None      # None, or [depth of parentheses, column of the first colon or None]
    for number, line in enumerate(lines, 1):
        cols = columns(line) if ":" in line else None

        # A method, a directive or a closing brace at column 0 starts over.
        if line[:1] in ("-", "+", "@", "}") and not in_comment:
            brackets = []
            declaration = None
        if DECLARATION.match(line) and not in_comment:
            declaration = [0, None]

        keyword = KEYWORD.match(line)
        if keyword and not in_comment and not line.lstrip().startswith(("//", "/*", "*")):
            colon = cols[keyword.end() - 1]
            first = None
            if declaration is not None and declaration[0] == 0:
                if not DECLARATION.match(line):
                    first = declaration[1]
            elif declaration is None and brackets and brackets[-1][0] == "[":
                first = brackets[-1][1]
            if first is not None and colon != first:
                problems.append((number, "colons", "the colon of %s: is at column %d; the first colon is at %d"
                                 % (keyword.group(1), colon + 1, first + 1)))

        # Walk the line to keep track of brackets, strings and comments.
        index = 0
        length = len(line)
        while index < length:
            character = line[index]
            if in_comment:
                if line.startswith("*/", index):
                    in_comment = False
                    index += 2
                else:
                    index += 1
                continue
            if line.startswith("//", index):
                break
            if line.startswith("/*", index):
                in_comment = True
                index += 2
                continue
            if character in "\"'":
                index += 1
                while index < length and line[index] != character:
                    index += 2 if line[index] == "\\" else 1
                index += 1
                continue
            if declaration is not None:
                if character == "(":
                    declaration[0] += 1
                elif character == ")":
                    declaration[0] -= 1
                elif declaration[0] == 0 and character == ":" and declaration[1] is None:
                    declaration[1] = cols[index]
                elif declaration[0] == 0 and character in ";{":
                    declaration = None
                    if character == "{":
                        brackets.append(["{", None])
                index += 1
                continue
            if character in "[({":
                brackets.append([character, None])
            elif character in "])}":
                opener = {"]": "[", ")": "(", "}": "{"}[character]
                while brackets and brackets[-1][0] != opener:
                    brackets.pop()
                if brackets:
                    brackets.pop()
            elif character == ":" and brackets and brackets[-1][0] == "[" and brackets[-1][1] is None:
                if not line.startswith("::", index) and not (index and line[index - 1] == ":"):
                    brackets[-1][1] = cols[index]
            index += 1
    return problems


def check_file(path, staged):
    if staged:
        data = subprocess.run(["git", "-C", REPO, "show", ":" + path], capture_output=True, check=True).stdout
    else:
        with open(os.path.join(REPO, path), "rb") as file:
            data = file.read()
    lines, problems = check_text(path, data)
    if lines is None:
        return problems
    if not path.endswith(DOCS):
        problems += check_whitespace(path, lines)
    if path.endswith(OBJC):
        problems += check_colons(path, lines)
    problems += check_spelling(path, lines)

    # Drop the kinds of problem this file is known to have, unless it has more of them now.
    for kind, allowed in KNOWN.items():
        count = sum(1 for problem in problems if problem[1] == kind)
        if 0 < count <= allowed.get(path, 0):
            problems = [problem for problem in problems if problem[1] != kind]
    return sorted(problems)


def checked(path):
    return path.endswith(TABBED + SPACED + DOCS) and not path.startswith(SKIPPED_FOLDERS)


def main(arguments):
    if arguments and arguments[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    staged = arguments == ["--staged"]
    if staged:
        # Deleted files have nothing to check.
        listing = subprocess.run(["git", "-C", REPO, "diff", "--cached", "--name-only", "--diff-filter=ACMR", "-z"],
                                 capture_output=True, check=True)
        paths = [path for path in listing.stdout.decode("utf-8").split("\0") if path]
    elif arguments:
        paths = [os.path.relpath(os.path.abspath(argument), REPO) for argument in arguments]
        missing = [path for path in paths if not os.path.isfile(os.path.join(REPO, path))]
        if missing:
            print("No such file: " + ", ".join(missing), file=sys.stderr)
            return 2
    else:
        listing = subprocess.run(["git", "-C", REPO, "ls-files", "-z"], capture_output=True, check=True)
        paths = [path for path in listing.stdout.decode("utf-8").split("\0") if path]
    paths = [path for path in paths if checked(path)]

    total = 0
    for path in paths:
        for number, kind, message in check_file(path, staged):
            print("%s:%d: %s" % (path, number, message))
            total += 1
    if total:
        print("\n%d style problem%s." % (total, "" if total == 1 else "s"))
        return 1
    if not staged:
        print("No style problems in %d file%s." % (len(paths), "" if len(paths) == 1 else "s"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
