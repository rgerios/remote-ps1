"""Executores: local (pwsh/bash no próprio servidor), SSH (asyncssh) e WinRM (pywinrm).

Todos recebem um `emit(stream, line)` e devolvem o exit code. Erros de conexão
levantam `Unreachable`; estouro de tempo levanta `asyncio.TimeoutError`.
"""
import asyncio
import base64
import html
import os
import re
import shutil
import tempfile
import time
from dataclasses import dataclass, field
from typing import Callable

from . import config
from .targets import split_host_port


class Unreachable(Exception):
    pass


class AuthFailed(Exception):
    pass


@dataclass
class ExecContext:
    job_id: str
    language: str            # "powershell" | "shell"
    script: str
    options: dict
    credentials: dict        # nunca persistido
    emit: Callable[[str, str], None]
    cancel: asyncio.Event = field(default_factory=asyncio.Event)


class LineBuffer:
    """Quebra blocos de saída em linhas completas por stream."""

    def __init__(self, emit):
        self.emit = emit
        self.buf = {"stdout": "", "stderr": ""}

    def feed(self, stream: str, chunk: str):
        if not chunk:
            return
        data = self.buf[stream] + chunk.replace("\r\n", "\n").replace("\r", "\n")
        *lines, rest = data.split("\n")
        for ln in lines:
            self.emit(stream, ln)
        self.buf[stream] = rest

    def flush(self):
        for s, rest in self.buf.items():
            if rest:
                self.emit(s, rest)
            self.buf[s] = ""


# --------------------------------------------------------------------------- local
async def run_local(target: str, ctx: ExecContext) -> int:
    if not config.ALLOW_LOCAL_EXEC:
        raise Unreachable("Execução local desabilitada (RUNNER_ALLOW_LOCAL=false)")
    if ctx.language == "powershell":
        exe = shutil.which("pwsh") or shutil.which("powershell")
        if not exe:
            raise Unreachable("pwsh não encontrado no servidor")
        suffix, cmd = ".ps1", [exe, "-NoLogo", "-NoProfile", "-NonInteractive", "-File"]
    else:
        exe = shutil.which("bash") or shutil.which("sh")
        suffix, cmd = ".sh", [exe]

    fd, path = tempfile.mkstemp(prefix="vr_", suffix=suffix)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(ctx.script)
    lb = LineBuffer(ctx.emit)
    proc = await asyncio.create_subprocess_exec(
        *cmd, path, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE,
        env={**os.environ, "TERM": "dumb", "NO_COLOR": "1"},
    )

    async def pump(reader, stream):
        while True:
            chunk = await reader.read(4096)
            if not chunk:
                break
            lb.feed(stream, chunk.decode("utf-8", "replace"))

    try:
        await asyncio.gather(pump(proc.stdout, "stdout"), pump(proc.stderr, "stderr"))
        return await proc.wait()
    finally:
        lb.flush()
        if proc.returncode is None:
            proc.kill()
        try:
            os.unlink(path)
        except OSError:
            pass


# --------------------------------------------------------------------------- SSH
async def run_ssh(target: str, ctx: ExecContext) -> int:
    import asyncssh

    host, port = split_host_port(target, int(ctx.options.get("port") or 22))
    cred = ctx.credentials
    kwargs = dict(
        host=host, port=port, username=cred.get("username") or None,
        connect_timeout=int(ctx.options.get("connect_timeout") or 10),
        known_hosts=(config.SSH_KNOWN_HOSTS if config.SSH_STRICT_HOST_KEYS else None),
    )
    if cred.get("private_key"):
        try:
            kwargs["client_keys"] = [asyncssh.import_private_key(cred["private_key"], cred.get("key_passphrase") or None)]
        except Exception as e:
            raise AuthFailed(f"Chave privada inválida: {e}")
    if cred.get("password"):
        kwargs["password"] = cred["password"]
    if not cred.get("private_key") and not cred.get("password"):
        kwargs["client_keys"] = None  # usa ssh-agent / ~/.ssh do servidor

    try:
        conn = await asyncssh.connect(**kwargs)
    except asyncssh.PermissionDenied as e:
        raise AuthFailed(f"Autenticação SSH negada: {e}")
    except (OSError, asyncssh.Error, asyncio.TimeoutError) as e:
        raise Unreachable(f"SSH {host}:{port} inacessível: {e}")

    use_sudo = bool(ctx.options.get("sudo"))
    if ctx.language == "powershell":
        # grava em arquivo temporário: "-Command -" via stdin quebra blocos multilinha
        remote = ("bash -c 'f=$(mktemp --suffix .ps1); cat > \"$f\"; "
                  "pwsh -NoLogo -NoProfile -NonInteractive -File \"$f\"; rc=$?; rm -f \"$f\"; exit $rc'")
    else:
        remote = "bash -s"
    if use_sudo:
        remote = f"sudo -S -p '' {remote}"

    lb = LineBuffer(ctx.emit)
    async with conn:
        proc = await conn.create_process(remote, encoding="utf-8", errors="replace")
        if use_sudo:
            proc.stdin.write((cred.get("sudo_password") or cred.get("password") or "") + "\n")
        proc.stdin.write(ctx.script if ctx.script.endswith("\n") else ctx.script + "\n")
        proc.stdin.write_eof()

        async def pump(reader, stream):
            while True:
                chunk = await reader.read(4096)
                if not chunk:
                    break
                lb.feed(stream, chunk)

        try:
            await asyncio.gather(pump(proc.stdout, "stdout"), pump(proc.stderr, "stderr"))
            await proc.wait()
        finally:
            lb.flush()
        return proc.exit_status if proc.exit_status is not None else -1


# --------------------------------------------------------------------------- WinRM
_CLIXML_S = re.compile(r"<S S=\"(?:Error|Warning|Verbose|Debug|Information)\">(.*?)</S>", re.S | re.I)


def _clean_clixml(text: str) -> str:
    """powershell.exe devolve stderr em CLIXML quando redirecionado; extrai só o texto."""
    if "#< CLIXML" not in text and "<Objs" not in text:
        return text
    parts = _CLIXML_S.findall(text)
    if not parts:
        return ""
    out = "".join(parts)
    out = re.sub(r"_x([0-9A-Fa-f]{4})_", lambda m: chr(int(m.group(1), 16)), out)
    return html.unescape(out)


_PS_PREAMBLE = (
    "$ProgressPreference='SilentlyContinue';"
    "try{[Console]::OutputEncoding=[Text.Encoding]::UTF8}catch{};"
    "$OutputEncoding=[Text.Encoding]::UTF8;\n"
)


def _encode_ps(cmd: str) -> str:
    return base64.b64encode(cmd.encode("utf-16-le")).decode()


def _winrm_blocking(target: str, ctx: ExecContext, loop: asyncio.AbstractEventLoop, cancel_flag: dict) -> int:
    import winrm
    from winrm.exceptions import InvalidCredentialsError, WinRMTransportError

    opts = ctx.options
    use_https = bool(opts.get("https"))
    host, port = split_host_port(target, int(opts.get("port") or (5986 if use_https else 5985)))
    endpoint = f"{'https' if use_https else 'http'}://{host}:{port}/wsman"
    cred = ctx.credentials
    timeout = int(opts.get("timeout") or 300)

    protocol = winrm.Protocol(
        endpoint=endpoint,
        transport=opts.get("auth") or "ntlm",
        username=cred.get("username"),
        password=cred.get("password"),
        server_cert_validation="validate" if opts.get("validate_cert") else "ignore",
        read_timeout_sec=max(timeout + 30, 60),
        operation_timeout_sec=20,
    )

    def emit(stream, line):
        loop.call_soon_threadsafe(ctx.emit, stream, line)

    lb = LineBuffer(emit)
    try:
        shell_id = protocol.open_shell(codepage=65001)
    except InvalidCredentialsError as e:
        raise AuthFailed(f"Credenciais WinRM inválidas: {e}")
    except (WinRMTransportError, Exception) as e:  # noqa: BLE001
        msg = str(e)
        if "401" in msg or "credentials" in msg.lower():
            raise AuthFailed(f"Credenciais WinRM rejeitadas: {msg}")
        raise Unreachable(f"WinRM {endpoint} inacessível: {msg}")

    try:
        # param() precisa ser a 1ª instrução: o script do usuário roda dentro de um scriptblock
        full = _PS_PREAMBLE + "& {\n" + ctx.script + "\n}\nexit $LASTEXITCODE\n"
        encoded = _encode_ps(full)
        ps = "powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass"

        if len(encoded) < 7000:
            command_id = protocol.run_command(shell_id, f"{ps} -EncodedCommand {encoded}")
        else:
            # Script grande: envia em blocos para um arquivo temporário e executa com -File
            b64 = base64.b64encode(full.encode("utf-8")).decode()
            name = f"vr_{ctx.job_id[:8]}_{abs(hash(target)) % 100000}"
            emit("system", f"Script grande ({len(full)} chars) — enviando em blocos…")
            for i in range(0, len(b64), 3000):
                chunk = b64[i:i + 3000]
                step = f"Add-Content -Path \"$env:TEMP\\{name}.b64\" -Value '{chunk}' -NoNewline"
                cid = protocol.run_command(shell_id, f"{ps} -EncodedCommand {_encode_ps(step)}")
                protocol.get_command_output(shell_id, cid)
                protocol.cleanup_command(shell_id, cid)
            runner = (
                f"$b=\"$env:TEMP\\{name}.b64\";$f=\"$env:TEMP\\{name}.ps1\";"
                "[IO.File]::WriteAllBytes($f,[Convert]::FromBase64String((Get-Content $b -Raw)));"
                "Remove-Item $b -Force;"
                "try{ & $f; $c=$LASTEXITCODE } finally { Remove-Item $f -Force -EA SilentlyContinue };"
                "if($c){exit $c}"
            )
            command_id = protocol.run_command(shell_id, f"{ps} -EncodedCommand {_encode_ps(runner)}")

        done, rc = False, -1
        started = time.monotonic()
        while not done:
            if cancel_flag.get("cancel"):
                raise asyncio.CancelledError()
            if time.monotonic() - started > timeout:
                raise asyncio.TimeoutError()
            try:
                out, err, rc, done = protocol._raw_get_command_output(shell_id, command_id)
            except Exception as e:  # noqa: BLE001 — timeouts de operação são normais (sem saída nova)
                if "OperationTimeout" in str(e) or "w:TimedOut" in str(e):
                    continue
                raise
            if out:
                lb.feed("stdout", out.decode("utf-8", "replace"))
            if err:
                cleaned = _clean_clixml(err.decode("utf-8", "replace"))
                if cleaned:
                    lb.feed("stderr", cleaned)
        lb.flush()
        try:
            protocol.cleanup_command(shell_id, command_id)
        except Exception:  # noqa: BLE001
            pass
        return rc
    finally:
        try:
            protocol.close_shell(shell_id)
        except Exception:  # noqa: BLE001
            pass


async def run_winrm(target: str, ctx: ExecContext) -> int:
    loop = asyncio.get_running_loop()
    flag = {"cancel": False}
    fut = loop.run_in_executor(None, _winrm_blocking, target, ctx, loop, flag)
    try:
        return await asyncio.shield(fut)
    except asyncio.CancelledError:
        flag["cancel"] = True
        raise


EXECUTORS = {"local": run_local, "ssh": run_ssh, "winrm": run_winrm}


async def tcp_probe(host: str, port: int, timeout: float = 2.5) -> tuple[bool, float, str]:
    t0 = time.perf_counter()
    try:
        r, w = await asyncio.wait_for(asyncio.open_connection(host, port), timeout)
        w.close()
        try:
            await w.wait_closed()
        except Exception:  # noqa: BLE001
            pass
        return True, (time.perf_counter() - t0) * 1000, "aberta"
    except asyncio.TimeoutError:
        return False, timeout * 1000, "timeout"
    except OSError as e:
        return False, (time.perf_counter() - t0) * 1000, e.strerror or str(e)
