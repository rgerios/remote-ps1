"""Persistência em SQLite: jobs, resultados por host, logs e scripts salvos."""
import json
import sqlite3
import threading
import time
from typing import Any

from . import config

_lock = threading.RLock()
_conn = sqlite3.connect(config.DB_PATH, check_same_thread=False)
_conn.row_factory = sqlite3.Row
_conn.execute("PRAGMA journal_mode=WAL")
_conn.execute("PRAGMA synchronous=NORMAL")

_conn.executescript(
    """
CREATE TABLE IF NOT EXISTS jobs (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    language TEXT NOT NULL,
    transport TEXT NOT NULL,
    script TEXT NOT NULL,
    targets TEXT NOT NULL,
    options TEXT NOT NULL,
    status TEXT NOT NULL,
    created_by TEXT,
    created_at REAL NOT NULL,
    started_at REAL,
    finished_at REAL
);
CREATE TABLE IF NOT EXISTS results (
    job_id TEXT NOT NULL,
    host TEXT NOT NULL,
    status TEXT NOT NULL,
    exit_code INTEGER,
    started_at REAL,
    finished_at REAL,
    lines INTEGER DEFAULT 0,
    error TEXT,
    PRIMARY KEY (job_id, host)
);
CREATE TABLE IF NOT EXISTS logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    job_id TEXT NOT NULL,
    host TEXT NOT NULL,
    ts REAL NOT NULL,
    stream TEXT NOT NULL,
    line TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_logs_job ON logs(job_id, id);
CREATE TABLE IF NOT EXISTS scripts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    language TEXT NOT NULL,
    description TEXT,
    content TEXT NOT NULL,
    updated_at REAL NOT NULL
);
"""
)
_conn.commit()

# Jobs que ficaram "running" após um restart do servidor são marcados como interrompidos
with _lock:
    _conn.execute("UPDATE jobs SET status='interrupted' WHERE status IN ('queued','running')")
    _conn.execute("UPDATE results SET status='interrupted' WHERE status IN ('queued','running','connecting')")
    _conn.commit()


def _rows(sql: str, args: tuple = ()) -> list[dict[str, Any]]:
    with _lock:
        return [dict(r) for r in _conn.execute(sql, args).fetchall()]


def _exec(sql: str, args: tuple = ()) -> int:
    with _lock:
        cur = _conn.execute(sql, args)
        _conn.commit()
        return cur.lastrowid


# ---------------- jobs ----------------
def create_job(job: dict) -> None:
    with _lock:
        _conn.execute(
            "INSERT INTO jobs(id,name,language,transport,script,targets,options,status,created_by,created_at)"
            " VALUES (?,?,?,?,?,?,?,?,?,?)",
            (job["id"], job["name"], job["language"], job["transport"], job["script"],
             json.dumps(job["targets"]), json.dumps(job["options"]), "queued", job["created_by"], time.time()),
        )
        _conn.executemany(
            "INSERT INTO results(job_id,host,status) VALUES (?,?,?)",
            [(job["id"], h, "queued") for h in job["targets"]],
        )
        _conn.commit()


def update_job(job_id: str, **fields) -> None:
    if not fields:
        return
    cols = ",".join(f"{k}=?" for k in fields)
    _exec(f"UPDATE jobs SET {cols} WHERE id=?", (*fields.values(), job_id))


def update_result(job_id: str, host: str, **fields) -> None:
    cols = ",".join(f"{k}=?" for k in fields)
    _exec(f"UPDATE results SET {cols} WHERE job_id=? AND host=?", (*fields.values(), job_id, host))


def insert_logs(batch: list[tuple]) -> None:
    if not batch:
        return
    with _lock:
        _conn.executemany("INSERT INTO logs(job_id,host,ts,stream,line) VALUES (?,?,?,?,?)", batch)
        _conn.commit()


def get_job(job_id: str) -> dict | None:
    rows = _rows("SELECT * FROM jobs WHERE id=?", (job_id,))
    if not rows:
        return None
    j = rows[0]
    j["targets"] = json.loads(j["targets"])
    j["options"] = json.loads(j["options"])
    return j


def get_results(job_id: str) -> list[dict]:
    return _rows("SELECT * FROM results WHERE job_id=? ORDER BY rowid", (job_id,))


def get_logs(job_id: str, host: str | None = None, limit: int = 20000) -> list[dict]:
    if host:
        return _rows("SELECT host,ts,stream,line FROM logs WHERE job_id=? AND host=? ORDER BY id LIMIT ?",
                     (job_id, host, limit))
    return _rows("SELECT host,ts,stream,line FROM logs WHERE job_id=? ORDER BY id LIMIT ?", (job_id, limit))


def list_jobs(limit: int = 100) -> list[dict]:
    return _rows(
        """SELECT j.id,j.name,j.language,j.transport,j.status,j.created_by,j.created_at,j.started_at,j.finished_at,
                  COUNT(r.host) AS total,
                  SUM(r.status='success') AS success,
                  SUM(r.status IN ('failed','error','timeout','unreachable')) AS failed
           FROM jobs j LEFT JOIN results r ON r.job_id=j.id
           GROUP BY j.id ORDER BY j.created_at DESC LIMIT ?""",
        (limit,),
    )


def delete_job(job_id: str) -> None:
    with _lock:
        for t in ("logs", "results"):
            _conn.execute(f"DELETE FROM {t} WHERE job_id=?", (job_id,))
        _conn.execute("DELETE FROM jobs WHERE id=?", (job_id,))
        _conn.commit()


def stats(days: int = 14) -> dict:
    since = time.time() - days * 86400
    totals = _rows(
        """SELECT COUNT(DISTINCT j.id) AS jobs, COUNT(r.host) AS hosts,
                  SUM(r.status='success') AS success,
                  SUM(r.status IN ('failed','error','timeout','unreachable')) AS failed,
                  AVG(CASE WHEN r.finished_at IS NOT NULL THEN r.finished_at-r.started_at END) AS avg_duration
           FROM jobs j LEFT JOIN results r ON r.job_id=j.id"""
    )[0]
    daily = _rows(
        """SELECT date(j.created_at,'unixepoch','localtime') AS day,
                  SUM(r.status='success') AS success,
                  SUM(r.status IN ('failed','error','timeout','unreachable')) AS failed,
                  COUNT(DISTINCT j.id) AS jobs
           FROM jobs j LEFT JOIN results r ON r.job_id=j.id
           WHERE j.created_at>=? GROUP BY day ORDER BY day""",
        (since,),
    )
    by_lang = _rows("SELECT language, COUNT(*) AS n FROM jobs GROUP BY language")
    by_transport = _rows("SELECT transport, COUNT(*) AS n FROM jobs GROUP BY transport")
    top = _rows("SELECT name, COUNT(*) AS n FROM jobs GROUP BY name ORDER BY n DESC LIMIT 6")
    return {"totals": totals, "daily": daily, "by_language": by_lang, "by_transport": by_transport, "top_scripts": top}


# ---------------- scripts salvos ----------------
def list_scripts() -> list[dict]:
    return _rows("SELECT * FROM scripts ORDER BY updated_at DESC")


def save_script(name: str, language: str, description: str, content: str, script_id: int | None = None) -> int:
    if script_id:
        _exec("UPDATE scripts SET name=?,language=?,description=?,content=?,updated_at=? WHERE id=?",
              (name, language, description, content, time.time(), script_id))
        return script_id
    return _exec("INSERT INTO scripts(name,language,description,content,updated_at) VALUES (?,?,?,?,?)",
                 (name, language, description, content, time.time()))


def delete_script(script_id: int) -> None:
    _exec("DELETE FROM scripts WHERE id=?", (script_id,))
