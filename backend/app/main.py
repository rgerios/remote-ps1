"""API e servidor web do Venosan Remote Runner."""
import asyncio
import csv
import io
import json
import logging
import re
from contextlib import asynccontextmanager
from typing import Literal

from fastapi import Depends, FastAPI, HTTPException, Request, Response, WebSocket, WebSocketDisconnect
from fastapi.responses import FileResponse, JSONResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from . import auth, config, store
from .analyzer import analyze as analyze_script
from .executors import tcp_probe
from .jobs import manager
from .targets import expand_targets, split_host_port

log = logging.getLogger("runner")


@asynccontextmanager
async def lifespan(app: FastAPI):
    manager.start()
    banner = "=" * 62
    print(f"{banner}\n  {config.APP_NAME} v{config.APP_VERSION}\n{banner}", flush=True)
    if config.GENERATED_PASSWORD:
        print(f"  [!] RUNNER_ADMIN_PASSWORD não definido. Senha temporária gerada:\n"
              f"      usuário: {config.ADMIN_USER}   senha: {config.ADMIN_PASSWORD}\n{banner}", flush=True)
    yield


app = FastAPI(title=config.APP_NAME, version=config.APP_VERSION, lifespan=lifespan,
              docs_url=None, redoc_url=None)


# Tudo é servido pela própria origem; estilos inline são usados pela interface.
CSP = ("default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; "
       "img-src 'self' data:; font-src 'self'; connect-src 'self'; "
       "object-src 'none'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'")


@app.middleware("http")
async def security_headers(request: Request, call_next):
    resp = await call_next(request)
    h = resp.headers
    h["X-Content-Type-Options"] = "nosniff"
    h["X-Frame-Options"] = "DENY"
    h["Referrer-Policy"] = "same-origin"
    h["Permissions-Policy"] = "camera=(), microphone=(), geolocation=(), payment=(), usb=()"
    h["Cross-Origin-Opener-Policy"] = "same-origin"
    h["Content-Security-Policy"] = CSP
    if config.COOKIE_SECURE:
        h["Strict-Transport-Security"] = "max-age=31536000"
    if request.url.path.startswith("/api/"):
        h["Cache-Control"] = "no-store"
    return resp


# ------------------------------------------------------------------ auth
class LoginIn(BaseModel):
    username: str
    password: str


@app.post("/api/login")
async def login(body: LoginIn, request: Request, response: Response):
    ip = request.client.host if request.client else "?"
    left = auth.login_blocked(ip)
    if left:
        raise HTTPException(429, f"Muitas tentativas. Tente novamente em {left // 60 + 1} min.")
    await asyncio.sleep(0.3)  # atenua força bruta
    if not auth.check_credentials(body.username, body.password):
        auth.register_failure(ip)
        log.warning("login falhou: usuário=%r ip=%s", body.username[:64], ip)
        raise HTTPException(401, "Usuário ou senha inválidos")
    auth.register_success(ip)
    log.info("login: usuário=%s ip=%s", body.username, ip)
    response.set_cookie(auth.COOKIE_NAME, auth.issue_token(body.username), httponly=True, path="/",
                        samesite="strict", secure=config.COOKIE_SECURE, max_age=config.SESSION_HOURS * 3600)
    return {"user": body.username}


@app.post("/api/logout")
async def logout(response: Response):
    response.delete_cookie(auth.COOKIE_NAME, path="/", httponly=True, samesite="strict",
                           secure=config.COOKIE_SECURE)
    return {"ok": True}


@app.get("/api/me")
async def me(user: str = Depends(auth.require_user)):
    return {"user": user, "version": config.APP_VERSION, "allow_local": config.ALLOW_LOCAL_EXEC,
            "max_targets": config.MAX_TARGETS, "max_concurrency": config.MAX_CONCURRENCY}


@app.get("/api/health")
async def health():
    return {"status": "online", "service": config.APP_NAME, "version": config.APP_VERSION}


# ------------------------------------------------------------------ templates & scripts
CATEGORIES = {"desktop": "Desktops Windows", "geral": "Windows · geral", "linux": "Servidores Linux"}


def _parse_template(path, language):
    content = path.read_text(encoding="utf-8")
    synopsis, desc = "", ""
    if language == "powershell":
        m = re.search(r"\.SYNOPSIS\s*\n\s*(.+)", content)
        d = re.search(r"\.DESCRIPTION\s*\n\s*(.+)", content)
    else:
        m = re.search(r"#\s*SYNOPSIS:\s*(.+)", content)
        d = re.search(r"#\s*DESCRIPTION:\s*(.+)", content)
    synopsis = m.group(1).strip() if m else path.stem.replace("_", " ").title()
    desc = d.group(1).strip() if d else ""
    synopsis = re.sub(r"^Desktop\s*-\s*", "", synopsis)
    cat = path.parent.name
    return {"id": f"tpl:{language}:{cat}/{path.name}", "builtin": True, "file": path.name, "name": synopsis,
            "description": desc, "language": language, "content": content,
            "category": CATEGORIES.get(cat, cat.replace("-", " ").title())}


@app.get("/api/scripts")
async def scripts(user: str = Depends(auth.require_user)):
    items = []
    for lang, folder, pattern in (("powershell", "powershell", "*.ps1"), ("shell", "shell", "*.sh")):
        d = config.TEMPLATES_DIR / folder
        if d.exists():
            items += [_parse_template(p, lang) for p in sorted(d.rglob(pattern))]
    order = list(CATEGORIES.values())
    items.sort(key=lambda x: (order.index(x["category"]) if x["category"] in order else 99, x["name"]))
    for s in store.list_scripts():
        items.append({**s, "id": f"usr:{s['id']}", "builtin": False, "category": "Meus scripts"})
    return items


class ScriptIn(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    language: Literal["powershell", "shell"]
    description: str = ""
    content: str = Field(min_length=1, max_length=500_000)
    id: int | None = None


@app.post("/api/scripts")
async def save_script(body: ScriptIn, user: str = Depends(auth.require_user)):
    sid = store.save_script(body.name, body.language, body.description, body.content, body.id)
    return {"id": f"usr:{sid}"}


@app.delete("/api/scripts/{sid}")
async def delete_script(sid: int, user: str = Depends(auth.require_user)):
    store.delete_script(sid)
    return {"ok": True}


# ------------------------------------------------------------------ sandbox
class AnalyzeIn(BaseModel):
    language: Literal["powershell", "shell"]
    script: str = Field(max_length=500_000)


@app.post("/api/analyze")
async def analyze(body: AnalyzeIn, user: str = Depends(auth.require_user)):
    if not body.script.strip():
        return {"issues": [], "summary": {"error": 0, "warning": 0, "info": 0}, "tools": {}, "fixed_indentation": None, "lines": 0}
    return await analyze_script(body.script, body.language)


# ------------------------------------------------------------------ alvos
class TargetsIn(BaseModel):
    text: str


@app.post("/api/targets/expand")
async def expand(body: TargetsIn, user: str = Depends(auth.require_user)):
    hosts, invalid = expand_targets(body.text, config.MAX_TARGETS)
    return {"hosts": hosts, "invalid": invalid, "count": len(hosts)}


class ProbeIn(BaseModel):
    text: str
    port: int = 5985


@app.post("/api/targets/probe")
async def probe(body: ProbeIn, user: str = Depends(auth.require_user)):
    hosts, invalid = expand_targets(body.text, config.MAX_TARGETS)
    sem = asyncio.Semaphore(100)

    async def one(h):
        host, port = split_host_port(h, body.port)
        async with sem:
            ok, ms, detail = await tcp_probe(host, port)
        return {"host": h, "port": port, "ok": ok, "ms": round(ms, 1), "detail": detail}

    results = await asyncio.gather(*(one(h) for h in hosts))
    return {"results": results, "invalid": invalid}


# ------------------------------------------------------------------ jobs
class JobIn(BaseModel):
    name: str = Field(default="Execução ad-hoc", max_length=120)
    language: Literal["powershell", "shell"]
    transport: Literal["winrm", "ssh", "local"]
    script: str = Field(min_length=1, max_length=500_000)
    targets: str = ""
    credentials: dict = {}
    options: dict = {}


@app.post("/api/jobs")
async def create_job(body: JobIn, user: str = Depends(auth.require_user)):
    if body.transport == "local":
        if not config.ALLOW_LOCAL_EXEC:
            raise HTTPException(403, "Execução local desabilitada neste servidor")
        hosts = ["localhost"]
    else:
        hosts, invalid = expand_targets(body.targets, config.MAX_TARGETS)
        if invalid:
            raise HTTPException(400, f"Alvos inválidos: {', '.join(invalid[:10])}")
        if not hosts:
            raise HTTPException(400, "Informe ao menos um alvo")
    allowed_opts = {"concurrency", "timeout", "port", "https", "auth", "validate_cert", "sudo", "connect_timeout"}
    opts = {k: v for k, v in body.options.items() if k in allowed_opts}
    cred = {k: v for k, v in body.credentials.items()
            if k in {"username", "password", "private_key", "key_passphrase", "sudo_password"} and v}
    job = manager.submit({"name": body.name, "language": body.language, "transport": body.transport,
                          "script": body.script, "targets": hosts, "options": opts, "credentials": cred}, user)
    log.info("job %s criado por %s: %s hosts via %s", job.id, user, len(hosts), body.transport)
    return {"id": job.id, "targets": hosts}


@app.get("/api/jobs")
async def list_jobs(user: str = Depends(auth.require_user)):
    return store.list_jobs(200)


@app.get("/api/jobs/{job_id}")
async def get_job(job_id: str, user: str = Depends(auth.require_user)):
    job = store.get_job(job_id)
    if not job:
        raise HTTPException(404, "Job não encontrado")
    return {"job": job, "results": store.get_results(job_id)}


@app.get("/api/jobs/{job_id}/logs")
async def get_logs(job_id: str, host: str | None = None, user: str = Depends(auth.require_user)):
    return store.get_logs(job_id, host)


@app.post("/api/jobs/{job_id}/cancel")
async def cancel_job(job_id: str, user: str = Depends(auth.require_user)):
    if not manager.cancel(job_id):
        raise HTTPException(409, "Job não está em execução")
    return {"ok": True}


@app.delete("/api/jobs/{job_id}")
async def delete_job(job_id: str, user: str = Depends(auth.require_user)):
    if job_id in manager.active:
        raise HTTPException(409, "Job em execução")
    store.delete_job(job_id)
    return {"ok": True}


@app.get("/api/jobs/{job_id}/export")
async def export_job(job_id: str, fmt: Literal["csv", "json"] = "csv", user: str = Depends(auth.require_user)):
    job = store.get_job(job_id)
    if not job:
        raise HTTPException(404, "Job não encontrado")
    results = store.get_results(job_id)
    logs = store.get_logs(job_id)
    by_host: dict[str, list[str]] = {}
    for l in logs:
        by_host.setdefault(l["host"], []).append(f"[{l['stream']}] {l['line']}")
    fname = f"venosan-runner_{job_id[:8]}"
    if fmt == "json":
        payload = {"job": job, "results": [{**r, "output": by_host.get(r["host"], [])} for r in results]}
        return Response(json.dumps(payload, ensure_ascii=False, indent=2), media_type="application/json",
                        headers={"Content-Disposition": f'attachment; filename="{fname}.json"'})
    buf = io.StringIO()
    w = csv.writer(buf, delimiter=";")
    w.writerow(["host", "status", "exit_code", "inicio", "fim", "duracao_s", "linhas", "erro", "saida"])
    for r in results:
        dur = round(r["finished_at"] - r["started_at"], 2) if r["finished_at"] and r["started_at"] else ""
        w.writerow([r["host"], r["status"], r["exit_code"], r["started_at"], r["finished_at"], dur,
                    r["lines"], r["error"] or "", "\n".join(by_host.get(r["host"], []))])
    return Response("﻿" + buf.getvalue(), media_type="text/csv; charset=utf-8",
                    headers={"Content-Disposition": f'attachment; filename="{fname}.csv"'})


@app.get("/api/stats")
async def stats(user: str = Depends(auth.require_user)):
    return store.stats()


# ------------------------------------------------------------------ websocket
@app.websocket("/ws/jobs/{job_id}")
async def ws_job(ws: WebSocket, job_id: str):
    if not auth.ws_user(ws):
        await ws.close(code=4401)
        return
    await ws.accept()
    q = manager.subscribe(job_id)  # assina antes do snapshot para não perder eventos
    if job_id in manager.active:
        manager._flush(manager.active[job_id])
    job = store.get_job(job_id)
    if not job:
        await ws.close(code=4404)
        return
    job.pop("script", None)
    await ws.send_json({"type": "snapshot", "job": job, "results": store.get_results(job_id),
                        "logs": store.get_logs(job_id, limit=5000)})
    if not q:
        await ws.send_json({"type": "eof"})
        await ws.close()
        return
    try:
        while True:
            ev = await q.get()
            await ws.send_json(ev)
            if ev.get("type") == "eof":
                break
    except WebSocketDisconnect:
        pass
    finally:
        manager.unsubscribe(job_id, q)
        try:
            await ws.close()
        except Exception:  # noqa: BLE001
            pass


# ------------------------------------------------------------------ frontend
app.mount("/assets", StaticFiles(directory=config.FRONTEND_DIR / "assets"), name="assets")


@app.get("/")
async def index():
    return FileResponse(config.FRONTEND_DIR / "index.html", headers={"Cache-Control": "no-cache"})
