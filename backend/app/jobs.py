"""Orquestração de jobs: fila por host, concorrência, timeout, cancelamento e fan-out via WebSocket."""
import asyncio
import time
import uuid

from . import config, store
from .executors import EXECUTORS, AuthFailed, ExecContext, Unreachable


class Job:
    def __init__(self, data: dict, credentials: dict):
        self.data = data
        self.id = data["id"]
        self.credentials = credentials
        self.subscribers: set[asyncio.Queue] = set()
        self.cancel = asyncio.Event()
        self.tasks: list[asyncio.Task] = []
        self.log_buffer: list[tuple] = []
        self.line_count: dict[str, int] = {}

    def broadcast(self, event: dict):
        for q in list(self.subscribers):
            try:
                q.put_nowait(event)
            except asyncio.QueueFull:
                pass


class JobManager:
    def __init__(self):
        self.active: dict[str, Job] = {}
        self._flusher: asyncio.Task | None = None

    def start(self):
        self._flusher = asyncio.create_task(self._flush_loop())

    async def _flush_loop(self):
        while True:
            await asyncio.sleep(0.5)
            for job in list(self.active.values()):
                self._flush(job)

    def _flush(self, job: Job):
        if job.log_buffer:
            batch, job.log_buffer = job.log_buffer, []
            store.insert_logs(batch)

    # ------------------------------------------------------------------
    def submit(self, payload: dict, user: str) -> Job:
        data = {
            "id": uuid.uuid4().hex,
            "name": payload["name"],
            "language": payload["language"],
            "transport": payload["transport"],
            "script": payload["script"],
            "targets": payload["targets"],
            "options": payload["options"],
            "created_by": user,
        }
        store.create_job(data)
        job = Job(data, payload.get("credentials") or {})
        self.active[job.id] = job
        asyncio.create_task(self._run(job))
        return job

    def subscribe(self, job_id: str) -> asyncio.Queue | None:
        job = self.active.get(job_id)
        if not job:
            return None
        q: asyncio.Queue = asyncio.Queue(maxsize=20000)
        job.subscribers.add(q)
        return q

    def unsubscribe(self, job_id: str, q: asyncio.Queue):
        job = self.active.get(job_id)
        if job:
            job.subscribers.discard(q)

    def cancel(self, job_id: str) -> bool:
        job = self.active.get(job_id)
        if not job:
            return False
        job.cancel.set()
        for t in job.tasks:
            t.cancel()
        return True

    # ------------------------------------------------------------------
    async def _run(self, job: Job):
        opts = job.data["options"]
        conc = max(1, min(int(opts.get("concurrency") or 10), config.MAX_CONCURRENCY))
        sem = asyncio.Semaphore(conc)
        t0 = time.time()
        store.update_job(job.id, status="running", started_at=t0)
        job.broadcast({"type": "job", "status": "running", "started_at": t0})

        async def one(host: str):
            async with sem:
                if job.cancel.is_set():
                    self._set_host(job, host, "cancelled")
                    return
                await self._run_host(job, host)

        job.tasks = [asyncio.create_task(one(h)) for h in job.data["targets"]]
        await asyncio.gather(*job.tasks, return_exceptions=True)

        # hosts que nunca chegaram a rodar por causa de cancelamento
        for r in store.get_results(job.id):
            if r["status"] in ("queued", "running", "connecting"):
                self._set_host(job, r["host"], "cancelled")

        status = "cancelled" if job.cancel.is_set() else "done"
        t1 = time.time()
        self._flush(job)
        store.update_job(job.id, status=status, finished_at=t1)
        job.broadcast({"type": "job", "status": status, "finished_at": t1})
        job.broadcast({"type": "eof"})
        await asyncio.sleep(30)  # mantém o canal aberto para quem acabou de conectar
        self.active.pop(job.id, None)

    def _set_host(self, job: Job, host: str, status: str, **extra):
        store.update_result(job.id, host, status=status, **extra)
        job.broadcast({"type": "host", "host": host, "status": status, **extra})

    async def _run_host(self, job: Job, host: str):
        opts = job.data["options"]
        timeout = int(opts.get("timeout") or 300)
        job.line_count[host] = 0

        def emit(stream: str, line: str):
            n = job.line_count.get(host, 0)
            if n >= config.MAX_LOG_LINES_PER_HOST:
                if n == config.MAX_LOG_LINES_PER_HOST:
                    line, stream = f"[log truncado após {n} linhas]", "system"
                else:
                    job.line_count[host] = n + 1
                    return
            job.line_count[host] = n + 1
            ts = time.time()
            job.log_buffer.append((job.id, host, ts, stream, line))
            job.broadcast({"type": "log", "host": host, "stream": stream, "line": line, "ts": ts})

        ctx = ExecContext(
            job_id=job.id, language=job.data["language"], script=job.data["script"],
            options=opts, credentials=job.credentials, emit=emit, cancel=job.cancel,
        )
        executor = EXECUTORS[job.data["transport"]]
        started = time.time()
        self._set_host(job, host, "running", started_at=started)
        emit("system", f"▶ Iniciando via {job.data['transport'].upper()} ({job.data['language']})")

        status, rc, err = "failed", None, None
        try:
            rc = await asyncio.wait_for(executor(host, ctx), timeout=timeout)
            status = "success" if rc == 0 else "failed"
            emit("system", f"■ Finalizado com exit code {rc}")
        except asyncio.TimeoutError:
            status, err = "timeout", f"Tempo limite de {timeout}s excedido"
        except asyncio.CancelledError:
            status, err = "cancelled", "Cancelado pelo operador"
        except AuthFailed as e:
            status, err = "error", str(e)
        except Unreachable as e:
            status, err = "unreachable", str(e)
        except Exception as e:  # noqa: BLE001
            status, err = "error", f"{type(e).__name__}: {e}"
        if err:
            emit("system", f"✖ {err}")
        finished = time.time()
        self._set_host(job, host, status, exit_code=rc, finished_at=finished,
                       lines=job.line_count.get(host, 0), error=err)


manager = JobManager()
