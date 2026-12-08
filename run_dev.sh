#!/usr/bin/env bash
# Sobe o Runner sem Docker (macOS/Linux). Requer Python 3.11+.
set -e
cd "$(dirname "$0")"
[ -d .venv ] || python3 -m venv .venv
. .venv/bin/activate
pip install -q -r backend/requirements.txt
[ -f .env ] && set -a && . ./.env && set +a
cd backend && exec uvicorn app.main:app --host 0.0.0.0 --port "${RUNNER_PORT:-8080}" --reload
