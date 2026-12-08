"""Sessão simples assinada com HMAC (sem dependências externas)."""
import base64
import hashlib
import hmac
import secrets
import time

from fastapi import HTTPException, Request, WebSocket

from . import config

COOKIE_NAME = "vr_session"


def _sign(payload: str) -> str:
    return hmac.new(config.SECRET_KEY.encode(), payload.encode(), hashlib.sha256).hexdigest()


def issue_token(user: str) -> str:
    exp = int(time.time()) + config.SESSION_HOURS * 3600
    payload = f"{user}|{exp}"
    raw = f"{payload}|{_sign(payload)}"
    return base64.urlsafe_b64encode(raw.encode()).decode()


def verify_token(token: str | None) -> str | None:
    if not token:
        return None
    try:
        raw = base64.urlsafe_b64decode(token.encode()).decode()
        user, exp, sig = raw.rsplit("|", 2)
    except Exception:
        return None
    if not hmac.compare_digest(sig, _sign(f"{user}|{exp}")):
        return None
    if int(exp) < time.time():
        return None
    return user


def _users() -> dict[str, str]:
    users = {config.ADMIN_USER: config.ADMIN_PASSWORD}
    # RUNNER_USERS="joao:SenhaForte1;maria:OutraSenha2" — operadores adicionais
    for pair in filter(None, (p.strip() for p in config.EXTRA_USERS.split(";"))):
        if ":" in pair:
            u, pw = pair.split(":", 1)
            users[u.strip()] = pw
    return users


def check_credentials(user: str, password: str) -> bool:
    expected = _users().get(user)
    # compara sempre, mesmo com usuário inexistente, para não vazar tempo de resposta
    ok = hmac.compare_digest(password.encode(), (expected or secrets.token_hex(16)).encode())
    return bool(expected) and ok


def require_user(request: Request) -> str:
    user = verify_token(request.cookies.get(COOKIE_NAME))
    if not user:
        raise HTTPException(status_code=401, detail="Sessão expirada ou inválida")
    return user


def ws_user(ws: WebSocket) -> str | None:
    return verify_token(ws.cookies.get(COOKIE_NAME))
