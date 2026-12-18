# Translates Scripts/View3D/vehicle_builder.gd into Python so the Blender
# generator builds exactly the same shapes as the game's code models.
import re, sys

def bal(t):
    t = re.sub(r'"[^"]*"', '', t.split("#")[0]) if '"' in t or "#" in t else t
    return t.count("(") + t.count("[") + t.count("{") - t.count(")") - t.count("]") - t.count("}")
def indent_of(line):
    return len(line) - len(line.lstrip("\t"))


def fix_expr(s):
    s = re.sub(r"\.map\(func\((\w+)\): return ", r".map(lambda \1: ", s)
    s = re.sub(r"\btrue\b", "True", s)
    s = re.sub(r"\bfalse\b", "False", s)
    s = re.sub(r"\bnull\b", "None", s)
    s = s.replace(".size()", ".__len__()")
    s = s.replace(".is_empty()", ".__len__() == 0")
    s = re.sub(r"\.has\(", ".__contains__(", s)
    s = re.sub(r"(\w+) is Color\b", r"isinstance(\1, Color)", s)
    s = re.sub(r"(\w+) is String\b", r"isinstance(\1, str)", s)
    s = s.replace("&&", " and ").replace("||", " or ")
    return s


def fix_map(s):
    while ".map(lambda " in s:
        k = s.index(".map(lambda ")
        # receiver: walk back over a balanced expression
        j = k - 1; d = 0
        while j >= 0:
            c = s[j]
            if c in ")]": d += 1
            elif c in "([":
                if d == 0: break
                d -= 1
            elif d == 0 and c in " ,=": break
            j -= 1
        recv = s[j + 1:k]
        # map(...) body until the matching close paren
        m = k + 5; d = 1; e = m
        while d:
            if s[e] == "(": d += 1
            elif s[e] == ")": d -= 1
            e += 1
        lam = s[m:e - 1]
        s = s[:j + 1] + "[(%s)(_x) for _x in %s]" % (lam, recv) + s[e:]
    return s


def strip_types(params):
    params = params.replace(":=", "=")
    params = re.sub(r"(\w+)\s*:\s*[A-Za-z_][\w\[\]]*", r"\1", params)
    return params



def translate(text):
    global match_stack, mcount
    raw = text.split("\n")
    src = []
    buf = None
    depth = 0
    for ln in raw:
        if not ln.strip().startswith("#"):
            ln = re.sub(r"\s+#[^\"]*$", "", ln)
        if buf is None:
            buf = ln
        else:
            buf += " " + re.sub(r"\s#.*$", "", ln.strip()) if not ln.strip().startswith("#") else ""
        depth += bal(ln)
        if depth <= 0:
            src.append(buf); buf = None; depth = 0
    if buf is not None:
        src.append(buf)
    out = []
    match_stack = []   # (indent, var, first_case_done)
    mcount = 0


    i = 0
    while i < len(src):
        line = src[i]
        stripped = line.strip()
        ind = indent_of(line)
        # Close match blocks we've left.
        if stripped and not stripped.startswith("#"):
            while match_stack and ind <= match_stack[-1][0]:
                match_stack.pop()
        if stripped.startswith("extends") or stripped.startswith("class_name"):
            i += 1
            continue
        if not stripped or stripped.startswith("#"):
            out.append(line.replace("\t", "    "))
            i += 1
            continue
        pre = "    " * ind
        # Inside a match: case lines are at match indent + 1 and get dedented.
        if match_stack and ind == match_stack[-1][0] + 1 and stripped.endswith(":"):
            m = match_stack[-1]
            case = stripped[:-1]
            pre = "    " * m[3]
            if case == "_":
                out.append(pre + "else:")
            else:
                kw = "elif" if m[2] else "if"
                out.append(pre + "%s %s in (%s,):" % (kw, m[1], fix_expr(case)))
                m[2] = True
            i += 1
            continue
        # Body lines inside a match lose one indentation level.
        depth = ind - sum(1 for m in match_stack if ind > m[0] + 1)
        pre = "    " * depth
        s = stripped
        mm = re.match(r"match (.*):$", s)
        if mm:
            mcount += 1
            var = "_m%d" % mcount
            out.append(pre + "%s = %s" % (var, fix_expr(mm.group(1))))
            match_stack.append([ind, var, False, depth])
            i += 1
            continue
        mm = re.match(r"(?:static )?func (\w+)\((.*)\)(?:\s*->\s*\w+)?:$", s)
        if mm:
            out.append(pre + "def %s(%s):" % (mm.group(1), fix_expr(strip_types(mm.group(2)))))
            i += 1
            continue
        mm = re.match(r"var (\w+)(?:\s*:\s*[\w\[\]]+)?\s*:?=\s*func\((.*)\):$", s)
        if mm:
            out.append(pre + "def %s(%s):" % (mm.group(1), strip_types(mm.group(2))))
            i += 1
            continue
        mm = re.match(r"(?:static )?(?:var|const) (\w+)(?:\s*:\s*[\w\[\]]+)?\s*:?=\s*(.*)$", s)
        if mm:
            s = "%s = %s" % (mm.group(1), mm.group(2))
        mm = re.match(r"(?:static )?var (\w+)(?:\s*:\s*[\w\[\]]+)?$", s)
        if mm:
            s = "%s = None" % mm.group(1)
        mm = re.match(r"for (\w+) in (.*):$", s)
        if mm:
            s = "for %s in it(%s):" % (mm.group(1), mm.group(2))
        s = re.sub(r"\bk / 2\b(?!\.)", "k // 2", s)
        out.append(pre + fix_map(fix_expr(s)))
        i += 1

    return "\n".join(out)



if __name__ == "__main__":
    open(sys.argv[2], "w").write(translate(open(sys.argv[1]).read()))
