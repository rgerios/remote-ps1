"""Configuração central — tudo vem de variáveis de ambiente (ver .env.example)."""
import os
import secrets
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parents[2]

def _env(name: str, default: str = "") -> str:
    return os.environ.get(name, default).strip()

APP_NAME = "Venosan Remote Runner"
APP_VERSION = "2.1.0"

DATA_DIR = Path(_env("RUNNER_DATA_DIR", str(BASE_DIR / "data")))
DATA_DIR.mkdir(parents=True, exist_ok=True)
DB_PATH = DATA_DIR / "runner.db"

FRONTEND_DIR = Path(_env("RUNNER_FRONTEND_DIR", str(BASE_DIR / "frontend")))
TEMPLATES_DIR = Path(_env("RUNNER_TEMPLATES_DIR", str(BASE_DIR / "templates")))

ADMIN_USER = _env("RUNNER_ADMIN_USER", "admin")
ADMIN_PASSWORD = _env("RUNNER_ADMIN_PASSWORD")
GENERATED_PASSWORD = False
if not ADMIN_PASSWORD:
    ADMIN_PASSWORD = secrets.token_urlsafe(12)
    GENERATED_PASSWORD = True

EXTRA_USERS = _env("RUNNER_USERS")

SECRET_KEY = _env("RUNNER_SECRET_KEY") or secrets.token_hex(32)
SESSION_HOURS = int(_env("RUNNER_SESSION_HOURS", "10"))
COOKIE_SECURE = _env("RUNNER_COOKIE_SECURE", "false").lower() == "true"

MAX_TARGETS = int(_env("RUNNER_MAX_TARGETS", "1024"))
MAX_CONCURRENCY = int(_env("RUNNER_MAX_CONCURRENCY", "50"))
ALLOW_LOCAL_EXEC = _env("RUNNER_ALLOW_LOCAL", "true").lower() == "true"
SSH_STRICT_HOST_KEYS = _env("RUNNER_SSH_STRICT_HOST_KEYS", "false").lower() == "true"
SSH_KNOWN_HOSTS = _env("RUNNER_SSH_KNOWN_HOSTS", str(Path.home() / ".ssh" / "known_hosts"))
MAX_LOG_LINES_PER_HOST = int(_env("RUNNER_MAX_LOG_LINES_PER_HOST", "5000"))
