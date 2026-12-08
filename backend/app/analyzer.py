"""Sandbox de análise estática: sintaxe, lint e indentação para PowerShell e Shell.

Nada é executado no destino. As ferramentas usadas, quando disponíveis no servidor:
  PowerShell: parser nativo ([Parser]::ParseInput via pwsh) + PSScriptAnalyzer (opcional)
  Shell:      bash -n + ShellCheck (opcional)
  Ambos:      verificador de indentação/estrutura próprio (com correção automática)
"""
import asyncio
import json
import os
import re
import shutil
import tempfile
from collections import Counter
from dataclasses import asdict, dataclass

SEV_ORDER = {"error": 0, "warning": 1, "info": 2}


@dataclass
class Issue:
    line: int
    col: int
    severity: str   # error | warning | info
    source: str     # parser | pssa | bash | shellcheck | indent
    rule: str
    message: str


# =====================================================================================
#  Indentação — modelo estrutural por linha
# =====================================================================================
_PS_HERE_OPEN = re.compile(r'@["\']\s*$')
_SH_HEREDOC = re.compile(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")


def _scan_ps(lines: list[str]):
    """Retorna, por linha: (nível_antes, fechamentos_no_início, delta, ignorar, continuação)."""
    info = []
    depth = 0
    in_block_comment = False
    here_end = None
    prev_continues = False
    for raw in lines:
        s = raw.rstrip("\n")
        if here_end:
            info.append((depth, 0, 0, True, False))
            if s.startswith(here_end):
                here_end = None
            continue
        if in_block_comment:
            info.append((depth, 0, 0, True, False))
            if "#>" in s:
                in_block_comment = False
            continue
        stripped = s.strip()
        if stripped.startswith("<#") and "#>" not in stripped[2:]:
            in_block_comment = True
            info.append((depth, 0, 0, True, False))
            continue
        # remove strings e comentários para contar delimitadores
        code, i, q = [], 0, None
        while i < len(s):
            ch = s[i]
            if q:
                if ch == "`" and q == '"':
                    i += 2
                    continue
                if ch == q:
                    if i + 1 < len(s) and s[i + 1] == q:  # '' escapado
                        i += 2
                        continue
                    q = None
                i += 1
                continue
            if ch in "'\"":
                q = ch
            elif ch == "#" and (i == 0 or s[i - 1] in " \t;({"):
                if s[i:i + 2] == "#>":
                    i += 2
                    continue
                if s.startswith("<#", max(0, i - 1)):
                    pass
                break
            elif ch == "`":
                i += 2
                continue
            else:
                code.append(ch)
            i += 1
        c = "".join(code)
        lead = re.match(r"^[\s\}\)\]]*", c).group(0)
        closers_first = sum(1 for ch in lead if ch in "})]")
        opens = sum(c.count(x) for x in "{([")
        closes = sum(c.count(x) for x in "})]")
        info.append((depth, closers_first, opens - closes, False, prev_continues))
        depth = max(0, depth + opens - closes)
        cs = c.rstrip()
        prev_continues = bool(cs) and (cs.endswith(("|", ",", "`", "=", "-and", "-or", "+")) or s.rstrip().endswith("`"))
        if _PS_HERE_OPEN.search(c.rstrip()) or re.search(r'@["\']\s*$', s.rstrip()):
            here_end = '"@' if s.rstrip().endswith('@"') else "'@"
    return info, depth


_SH_OPENERS = {"if", "while", "until", "for", "select", "case", "{"}
_SH_CLOSERS = {"fi", "done", "esac", "}"}
_SH_MIDS = {"then", "do", "else", "elif"}
_SH_CMD_SPLIT = re.compile(r"&&|\|\||[;&|()`]|\$\(")


def _sh_strip(s: str) -> str:
    out, q, i = [], None, 0
    while i < len(s):
        ch = s[i]
        if q:
            if ch == "\\" and q == '"':
                i += 2
                continue
            if ch == q:
                q = None
            i += 1
            continue
        if ch in "'\"":
            q = ch
            out.append("_")
        elif ch == "#" and (i == 0 or s[i - 1] in " \t;"):
            break
        elif ch == "\\":
            i += 2
            out.append("_")
            continue
        else:
            out.append(ch)
        i += 1
    return "".join(out)


def _sh_cmd_words(code: str) -> list[str]:
    """Primeira palavra de cada comando da linha (+ palavras após then/do/else)."""
    words = []
    for seg in _SH_CMD_SPLIT.split(code):
        toks = seg.split()
        while toks:
            w = toks.pop(0)
            words.append(w)
            if w not in _SH_MIDS:
                break
    return words


def _scan_sh(lines: list[str]):
    info = []
    depth = 0
    heredoc = None
    case_stack: list[bool] = []  # True quando dentro do corpo de um padrão do case
    prev_continues = False
    for raw in lines:
        s = raw.rstrip("\n")
        if heredoc:
            info.append((depth, 0, 0, True, False))
            if s.strip() == heredoc:
                heredoc = None
            continue
        c = _sh_strip(s)
        st = c.strip()
        words = _sh_cmd_words(c)
        first = words[0] if words else ""
        closers_first = 0
        delta = 0

        # padrão de case: "a|b)" dentro de um case (fora do corpo de outro padrão)
        if case_stack and not case_stack[-1] and st and first != "esac" and re.match(r"^\(?[^()]*\)", st):
            case_stack[-1] = True
            delta += 1
            if st.endswith(";;"):
                case_stack[-1] = False
                delta -= 1
            info.append((depth, 0, delta, False, prev_continues))
            depth = max(0, depth + delta)
            prev_continues = False
            continue

        if first in _SH_CLOSERS or first in ("then", "do", "else", "elif"):
            closers_first = 1
        if first == "esac" and case_stack and case_stack[-1]:
            closers_first = 2

        for w in words:
            if w in _SH_OPENERS:
                delta += 1
                if w == "case":
                    case_stack.append(False)
            elif w in _SH_CLOSERS:
                if w == "esac" and case_stack:
                    if case_stack[-1]:
                        delta -= 1
                    case_stack.pop()
                delta -= 1
        if st.endswith(";;") and case_stack and case_stack[-1]:
            case_stack[-1] = False
            delta -= 1
            # ";;" sozinho fecha o padrão mas a própria linha ainda é corpo
        info.append((depth, closers_first, delta, False, prev_continues))
        depth = max(0, depth + delta)
        prev_continues = s.rstrip().endswith(("\\", "|", "&&", "||"))
        hd = _SH_HEREDOC.search(c)
        if hd:
            heredoc = hd.group(2)
    return info, depth


def _detect_unit(lines: list[str], default: int) -> int:
    widths = [len(l) - len(l.lstrip(" ")) for l in lines if l.strip() and not l.startswith("\t")]
    deltas = Counter()
    prev = 0
    for w in widths:
        if w > prev:
            deltas[w - prev] += 1
        prev = w
    for unit, _ in deltas.most_common():
        if unit in (2, 3, 4, 8):
            return unit
    return default


def check_indentation(script: str, language: str) -> tuple[list[Issue], str]:
    lines = script.split("\n")
    issues: list[Issue] = []
    default = 4 if language == "powershell" else 2
    unit = _detect_unit(lines, default)
    info, final_depth = (_scan_ps if language == "powershell" else _scan_sh)(lines)

    uses_tabs = sum(1 for l in lines if l.startswith("\t"))
    uses_spaces = sum(1 for l in lines if l.startswith(" "))
    mixed_style = uses_tabs and uses_spaces

    fixed = []
    mismatches = 0
    for n, (line, (depth, closers, _delta, skip, cont)) in enumerate(zip(lines, info), start=1):
        if skip or not line.strip():
            fixed.append(line if skip else "")
            continue
        lead = line[: len(line) - len(line.lstrip(" \t"))]
        if " " in lead and "\t" in lead:
            issues.append(Issue(n, 1, "warning", "indent", "mixed-tabs-spaces", "Tabs e espaços misturados na mesma indentação."))
        elif mixed_style and lead.startswith("\t") and uses_spaces > uses_tabs:
            issues.append(Issue(n, 1, "info", "indent", "tab-indent", "Linha indentada com TAB; o restante do arquivo usa espaços."))
        if line.rstrip() != line and line.strip():
            issues.append(Issue(n, len(line.rstrip()) + 1, "info", "indent", "trailing-whitespace", "Espaços em branco no fim da linha."))

        expected_lvl = max(0, depth - closers) + (1 if cont else 0)
        actual = len(lead.expandtabs(unit))
        expected = expected_lvl * unit
        if cont:
            ok = actual >= max(0, (expected_lvl - 1)) * unit  # continuação: tolera alinhamento livre
        else:
            ok = actual == expected
        if not ok:
            mismatches += 1
            issues.append(Issue(n, 1, "warning", "indent", "unexpected-indent",
                                f"Indentação de {actual} espaço(s); esperado {expected} (nível {expected_lvl}, unidade {unit})."))
        new_lead = " " * (expected if not cont else max(actual, expected))
        fixed.append(new_lead + line.lstrip(" \t").rstrip())

    if final_depth > 0:
        kind = "chaves/parênteses" if language == "powershell" else "blocos (fi/done/esac/})"
        issues.append(Issue(len(lines), 1, "error", "indent", "unclosed-block",
                            f"{final_depth} {kind} aberto(s) sem fechamento até o fim do arquivo."))
    return issues, "\n".join(fixed)


# =====================================================================================
#  Ferramentas externas
# =====================================================================================
_PS_ANALYZER = r"""
param([string]$Path)
$ErrorActionPreference = 'Stop'
$code = [IO.File]::ReadAllText($Path)
$tokens = $null; $errors = $null
[void][System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$tokens, [ref]$errors)
$out = [ordered]@{
  parser = @($errors | ForEach-Object { [ordered]@{ line = $_.Extent.StartLineNumber; col = $_.Extent.StartColumnNumber; id = $_.ErrorId; msg = $_.Message } })
  pssa = $null
}
if (-not $errors -and (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
  try {
    Import-Module PSScriptAnalyzer -ErrorAction Stop
    $exclude = @('PSAvoidUsingWriteHost','PSUseShouldProcessForStateChangingFunctions','PSAvoidUsingPositionalParameters')
    $out.pssa = @(Invoke-ScriptAnalyzer -ScriptDefinition $code -ExcludeRule $exclude | ForEach-Object {
      [ordered]@{ line = $_.Line; col = $_.Column; rule = $_.RuleName; severity = "$($_.Severity)"; msg = $_.Message } })
  } catch { $out.pssa = @() }
}
$out | ConvertTo-Json -Depth 5 -Compress
"""


async def _run(cmd: list[str], timeout: int = 40, stdin: bytes | None = None) -> tuple[int, str, str]:
    proc = await asyncio.create_subprocess_exec(
        *cmd, stdin=asyncio.subprocess.PIPE if stdin is not None else asyncio.subprocess.DEVNULL,
        stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE,
    )
    try:
        out, err = await asyncio.wait_for(proc.communicate(stdin), timeout)
    except asyncio.TimeoutError:
        proc.kill()
        raise
    return proc.returncode, out.decode("utf-8", "replace"), err.decode("utf-8", "replace")


async def _analyze_ps(path: str, tools: dict) -> list[Issue]:
    pwsh = shutil.which("pwsh")
    tools["pwsh_parser"] = bool(pwsh)
    if not pwsh:
        return []
    fd, helper = tempfile.mkstemp(suffix=".ps1", prefix="vr_an_")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(_PS_ANALYZER)
    try:
        rc, out, err = await _run([pwsh, "-NoLogo", "-NoProfile", "-NonInteractive", "-File", helper, "-Path", path], timeout=60)
    finally:
        os.unlink(helper)
    try:
        data = json.loads(out.strip().splitlines()[-1]) if out.strip() else {}
    except (json.JSONDecodeError, IndexError):
        return [Issue(1, 1, "info", "parser", "analyzer-failed", f"Analisador PowerShell indisponível: {err.strip()[:200]}")]
    issues = [Issue(e["line"], e["col"], "error", "parser", e.get("id") or "ParseError", e["msg"]) for e in (data.get("parser") or [])]
    tools["psscriptanalyzer"] = data.get("pssa") is not None
    sev_map = {"Error": "error", "ParseError": "error", "Warning": "warning", "Information": "info"}
    for r in data.get("pssa") or []:
        issues.append(Issue(r["line"] or 1, r["col"] or 1, sev_map.get(r["severity"], "info"), "pssa", r["rule"], r["msg"]))
    return issues


_BASH_ERR = re.compile(r"line (\d+): (.*)")


async def _analyze_sh(path: str, tools: dict) -> list[Issue]:
    issues: list[Issue] = []
    bash = shutil.which("bash")
    tools["bash_n"] = bool(bash)
    syntax_ok = True
    if bash:
        rc, out, err = await _run([bash, "-n", path], timeout=15)
        if rc != 0:
            syntax_ok = False
            for ln in err.splitlines():
                m = _BASH_ERR.search(ln)
                if m:
                    issues.append(Issue(int(m.group(1)), 1, "error", "bash", "syntax", m.group(2).strip()))
    sc = shutil.which("shellcheck")
    tools["shellcheck"] = bool(sc)
    if sc:
        rc, out, err = await _run([sc, "-f", "json1", "-s", "bash", "-S", "info", path], timeout=30)
        try:
            for c in json.loads(out or "{}").get("comments", []):
                sev = {"error": "error", "warning": "warning"}.get(c["level"], "info")
                if not syntax_ok and sev == "error":
                    continue  # já reportado pelo bash -n
                issues.append(Issue(c["line"], c["column"], sev, "shellcheck", f"SC{c['code']}", c["message"]))
        except json.JSONDecodeError:
            pass
    return issues


_PS_SCOPES = {"env", "global", "script", "local", "private", "using", "variable", "function", "alias", "workflow"}
_PS_VAR_COLON = re.compile(r"\$([A-Za-z_][A-Za-z0-9_]*):(?=[A-Za-z0-9_\\/])")
_PS_ALIASES = re.compile(r"(?:^|[|;{(]\s*)(\?|%|gci|gc|ls|dir|cat|echo|kill|sleep|iex|iwr|irm|ft|fl|gwmi)\s", re.I)


def ps_heuristics(script: str) -> list[Issue]:
    """Armadilhas comuns que o parser aceita mas que quebram em execução."""
    issues = []
    for n, line in enumerate(script.split("\n"), start=1):
        code = line.split(" #", 1)[0]
        for m in re.finditer(r'"([^"`]|`.)*"', code):
            for v in _PS_VAR_COLON.finditer(m.group(0)):
                if v.group(1).lower() not in _PS_SCOPES:
                    issues.append(Issue(n, m.start() + v.start() + 1, "warning", "heuristic", "var-colon-in-string",
                                        f'"${v.group(1)}:" é lido como variável com escopo/drive e resulta vazio; use "${{{v.group(1)}}}:".'))
        if re.search(r"(?i)\b(Invoke-Expression|iex)\b", code):
            issues.append(Issue(n, 1, "info", "heuristic", "invoke-expression", "Invoke-Expression executa texto arbitrário; prefira chamar o comando diretamente."))
        if re.search(r"(?i)-(Password|Pass|Senha)\s+['\"][^'\"]+['\"]", code) or re.search(r"(?i)ConvertTo-SecureString\s+['\"][^'\"]+['\"]\s+-AsPlainText", code):
            issues.append(Issue(n, 1, "warning", "heuristic", "hardcoded-password", "Senha em texto no script; use as credenciais do Runner ou um cofre."))
    return issues


def sh_heuristics(script: str) -> list[Issue]:
    issues = []
    lines = script.split("\n")
    if lines and lines[0].startswith("#!") and "\r" in script:
        issues.append(Issue(1, 1, "error", "heuristic", "crlf", "Quebras de linha Windows (CRLF) — o bash falhará com '\\r: command not found'."))
    for n, line in enumerate(lines, start=1):
        if re.search(r"\brm\s+-[a-zA-Z]*r[a-zA-Z]*f?\s+(/|\$[A-Za-z_]+/?)(\s|$)", line):
            issues.append(Issue(n, 1, "warning", "heuristic", "dangerous-rm", "rm recursivo em raiz ou variável sem validação; use \"${VAR:?}\"."))
    return issues


async def analyze(script: str, language: str) -> dict:
    tools: dict = {}
    fd, path = tempfile.mkstemp(suffix=".ps1" if language == "powershell" else ".sh", prefix="vr_sb_")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(script)
    try:
        ext = await (_analyze_ps(path, tools) if language == "powershell" else _analyze_sh(path, tools))
    except asyncio.TimeoutError:
        ext = [Issue(1, 1, "info", "parser", "timeout", "A análise externa excedeu o tempo limite.")]
    finally:
        os.unlink(path)

    ext += ps_heuristics(script) if language == "powershell" else sh_heuristics(script)
    indent_issues, fixed = check_indentation(script, language)
    tools["indent"] = True
    # se o parser já apontou erro estrutural, o "bloco não fechado" do verificador é redundante
    if any(i.severity == "error" for i in ext):
        indent_issues = [i for i in indent_issues if i.rule != "unclosed-block"]
    issues = sorted(ext + indent_issues, key=lambda i: (i.line, SEV_ORDER[i.severity], i.col))
    summary = Counter(i.severity for i in issues)
    return {
        "issues": [asdict(i) for i in issues],
        "summary": {"error": summary.get("error", 0), "warning": summary.get("warning", 0), "info": summary.get("info", 0)},
        "tools": tools,
        "fixed_indentation": fixed if fixed != script.rstrip("\n") and fixed != script else None,
        "lines": script.count("\n") + 1,
    }
