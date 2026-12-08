/* Venosan Remote Runner — SPA (vanilla JS, sem build) */
(() => {
"use strict";

// ------------------------------------------------------------------ constantes
// Logo oficial opcional: coloque o arquivo em frontend/assets/brand/logo.svg (servido localmente, compatível com a CSP)
const LOGO_URL = "/assets/brand/logo.svg";
const C = { red: "#E50019", red7: "#B80014", navy: "#171A27", green: "#6FAB72", green7: "#3F7F48", sage: "#97BE8E",
            sand: "#EDD29E", amber: "#D9922B", slate: "#7A8494", gray: "#B2B8C0", line: "#EFEFEC", blue: "#3949AB" };
const ST = {
  success:     { c: C.green,  t: "Sucesso" },
  failed:      { c: C.red,    t: "Falha" },
  error:       { c: C.red7,   t: "Erro" },
  timeout:     { c: C.amber,  t: "Timeout" },
  unreachable: { c: C.slate,  t: "Inacessível" },
  running:     { c: C.blue,   t: "Executando" },
  queued:      { c: "#D5D8DE", t: "Na fila" },
  cancelled:   { c: "#B59E84", t: "Cancelado" },
  interrupted: { c: "#B59E84", t: "Interrompido" },
  done:        { c: C.green,  t: "Concluído" },
};
const ST_ORDER = ["success", "failed", "error", "timeout", "unreachable", "running", "queued", "cancelled", "interrupted"];
const HOST_COLORS = ["#FF7A88", "#9CD3A0", "#8FB8FF", "#EDD29E", "#C9A7FF", "#F4A261", "#7FDBCA", "#FFB3C1", "#B5E48C", "#A0C4FF"];
const TRANSPORT = { winrm: "WinRM", ssh: "SSH", local: "Local" };
const LANG = { powershell: "PowerShell", shell: "Shell" };
const PORT_PRESETS = [[5985, "WinRM HTTP (5985)"], [5986, "WinRM HTTPS (5986)"], [22, "SSH (22)"], [3389, "RDP (3389)"], [445, "SMB (445)"], [443, "HTTPS (443)"]];

const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const fmtDate = ts => ts ? new Date(ts * 1000).toLocaleString("pt-BR", { day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" }) : "—";
const fmtTime = ts => new Date(ts * 1000).toLocaleTimeString("pt-BR", { hour12: false });
const fmtDur = s => s == null || isNaN(s) ? "—" : s < 60 ? `${s.toFixed(1)}s` : `${Math.floor(s / 60)}m${String(Math.round(s % 60)).padStart(2, "0")}s`;
const pill = st => `<span class="pill st-${st}">${esc(ST[st]?.t || st)}</span>`;
const langTag = l => `<span class="tag-lang ${l === "powershell" ? "tag-ps" : "tag-sh"}">${l === "powershell" ? "PS1" : "SH"}</span>`;
const store = {
  get(k, d) { try { return JSON.parse(localStorage.getItem("vr:" + k)) ?? d; } catch { return d; } },
  set(k, v) { try { localStorage.setItem("vr:" + k, JSON.stringify(v)); } catch { /* armazenamento indisponível */ } },
};

Chart.defaults.font.family = "Barlow, system-ui, sans-serif";
Chart.defaults.font.size = 12.5;
Chart.defaults.color = "#6B6766";
Chart.defaults.plugins.legend.labels.usePointStyle = true;
Chart.defaults.plugins.legend.labels.boxWidth = 8;
Chart.defaults.plugins.tooltip.backgroundColor = C.navy;
Chart.defaults.plugins.tooltip.padding = 10;
Chart.defaults.plugins.tooltip.cornerRadius = 8;

// ------------------------------------------------------------------ infra
async function api(path, opts = {}) {
  const res = await fetch(path, {
    method: opts.method || (opts.body ? "POST" : "GET"),
    headers: opts.body ? { "Content-Type": "application/json" } : {},
    body: opts.body ? JSON.stringify(opts.body) : undefined,
    credentials: "same-origin",
  });
  if (res.status === 401 && !path.endsWith("/login")) { showLogin(); throw new Error("Sessão expirada"); }
  const ct = res.headers.get("content-type") || "";
  const data = ct.includes("json") ? await res.json() : await res.text();
  if (!res.ok) throw new Error(data?.detail ? (typeof data.detail === "string" ? data.detail : JSON.stringify(data.detail)) : `HTTP ${res.status}`);
  return data;
}
function toast(msg, err = false) {
  const t = document.createElement("div");
  t.className = "toast" + (err ? " err" : "");
  t.textContent = msg;
  $("#toasts").appendChild(t);
  setTimeout(() => t.remove(), 4200);
}
function renderBrands() {
  $$("[data-brand]").forEach(el => {
    const light = el.dataset.brand === "light";
    const word = `<div class="wordmark">VENOSAN<small>REMOTE RUNNER · TI</small></div>`;
    if (light) { el.innerHTML = word; return; }
    el.innerHTML = `<img src="${LOGO_URL}" alt="Venosan"><div class="brand-tag">Remote Runner · TI</div>`;
    el.querySelector("img").onerror = () => { el.innerHTML = word; };
  });
}

let charts = [];
function chart(canvas, cfg) { const c = new Chart(canvas, cfg); charts.push(c); return c; }
function destroyCharts() { charts.forEach(c => c.destroy()); charts = []; }

// ------------------------------------------------------------------ sessão
let ME = null;
function showLogin() {
  $("#app").classList.add("hidden");
  $("#login").classList.remove("hidden");
  setTimeout(() => $("#lu").focus(), 50);
}
async function boot() {
  renderBrands();
  try {
    ME = await api("/api/me");
    $("#login").classList.add("hidden");
    $("#app").classList.remove("hidden");
    $("#userName").textContent = ME.user;
    $("#avatar").textContent = ME.user[0].toUpperCase();
    $("#appVersion").textContent = "v" + ME.version;
    route();
  } catch { showLogin(); }
}
$("#loginForm").addEventListener("submit", async e => {
  e.preventDefault();
  $("#loginErr").classList.add("hidden");
  try {
    await api("/api/login", { body: { username: $("#lu").value, password: $("#lp").value } });
    $("#lp").value = "";
    boot();
  } catch (err) { $("#loginErr").textContent = err.message; $("#loginErr").classList.remove("hidden"); }
});
$("#logoutBtn").onclick = async () => { await api("/api/logout", { method: "POST" }).catch(() => {}); location.hash = ""; showLogin(); };

setInterval(async () => {
  if (!ME) return;
  try {
    await api("/api/health");
    $("#srvDot").style.background = C.green; $("#srvTxt").textContent = "Servidor online";
  } catch { $("#srvDot").style.background = C.red; $("#srvTxt").textContent = "Servidor indisponível"; }
}, 15000);

// ------------------------------------------------------------------ roteador
let cleanup = null;
const ROUTES = {
  painel: { title: "Painel", crumb: "Visão geral das execuções", fn: viewDashboard },
  executar: { title: "Nova execução", crumb: "Editor · alvos · credenciais", fn: viewExecute },
  historico: { title: "Execuções", crumb: "Histórico e auditoria", fn: viewHistory },
  job: { title: "Execução", crumb: "Acompanhamento em tempo real", fn: viewJob },
  biblioteca: { title: "Biblioteca de scripts", crumb: "Modelos PowerShell e Shell", fn: viewLibrary },
  rede: { title: "Teste de conectividade", crumb: "Portas WinRM, SSH e outras", fn: viewNetwork },
};
function route() {
  if (!ME) return;
  if (cleanup) { cleanup(); cleanup = null; }
  destroyCharts();
  const [name, arg] = (location.hash.replace(/^#\/?/, "") || "painel").split("/");
  const r = ROUTES[name] || ROUTES.painel;
  $$("#nav a").forEach(a => a.classList.toggle("active", a.dataset.r === name || (name === "job" && a.dataset.r === "historico")));
  $("#title").textContent = r.title;
  $("#crumb").textContent = "Venosan · " + r.crumb;
  $("#view").innerHTML = "";
  window.scrollTo(0, 0);
  r.fn($("#view"), arg);
}
window.addEventListener("hashchange", route);

// ================================================================== PAINEL
async function viewDashboard(v) {
  v.innerHTML = `
  <div class="grid g-4" id="kpis"></div>
  <div class="grid g-main" style="margin-top:18px">
    <div class="card"><div class="card-h"><h3>Hosts processados por dia</h3><span class="spacer"></span><span class="muted" style="font-size:13px">últimos 14 dias</span></div>
      <div class="card-b"><div class="chart-box tall"><canvas id="chDaily"></canvas></div></div></div>
    <div class="card"><div class="card-h"><h3>Distribuição</h3></div>
      <div class="card-b grid g-2" style="gap:8px"><div class="chart-box tall"><canvas id="chTransport"></canvas></div><div class="chart-box tall"><canvas id="chLang"></canvas></div></div></div>
  </div>
  <div class="grid g-main" style="margin-top:18px">
    <div class="card"><div class="card-h"><h3>Execuções recentes</h3><span class="spacer"></span><a class="btn btn-sm" href="#/historico">Ver todas</a></div><div id="recent"></div></div>
    <div class="card"><div class="card-h"><h3>Scripts mais usados</h3></div><div class="card-b"><div class="chart-box tall"><canvas id="chTop"></canvas></div></div></div>
  </div>`;
  const [s, jobs] = await Promise.all([api("/api/stats"), api("/api/jobs")]);
  const t = s.totals;
  const rate = t.hosts ? Math.round((t.success || 0) / Math.max(1, (t.success || 0) + (t.failed || 0)) * 100) : 0;
  const kpi = (label, value, sub, accent) => `<div class="card kpi" style="--accent:${accent}"><span class="bar"></span><div class="label">${label}</div><div class="value">${value}</div><div class="sub">${sub}</div></div>`;
  $("#kpis").innerHTML =
    kpi("Execuções", t.jobs || 0, `${jobs.filter(j => j.status === "running").length} em andamento`, C.red) +
    kpi("Hosts processados", t.hosts || 0, `${t.success || 0} com sucesso`, C.navy) +
    kpi("Taxa de sucesso", rate + "%", `${t.failed || 0} falhas, timeouts ou inacessíveis`, C.green) +
    kpi("Duração média por host", fmtDur(t.avg_duration), "da conexão ao exit code", C.amber);

  const days = [];
  for (let i = 13; i >= 0; i--) { const d = new Date(Date.now() - i * 864e5); days.push(d.toISOString().slice(0, 10)); }
  const byDay = Object.fromEntries(s.daily.map(d => [d.day, d]));
  chart($("#chDaily"), {
    type: "bar",
    data: { labels: days.map(d => d.slice(8, 10) + "/" + d.slice(5, 7)),
      datasets: [
        { label: "Sucesso", data: days.map(d => byDay[d]?.success || 0), backgroundColor: C.green, borderRadius: 5, stack: "s" },
        { label: "Falha / inacessível", data: days.map(d => byDay[d]?.failed || 0), backgroundColor: C.red, borderRadius: 5, stack: "s" },
      ] },
    options: { maintainAspectRatio: false, scales: { x: { grid: { display: false } }, y: { beginAtZero: true, ticks: { precision: 0 }, grid: { color: C.line } } },
               plugins: { legend: { position: "bottom" } } },
  });
  const doughnut = (el, rows, key, labels, colors, title) => chart(el, {
    type: "doughnut",
    data: { labels: rows.length ? rows.map(r => labels[r[key]] || r[key]) : ["Sem dados"],
            datasets: [{ data: rows.length ? rows.map(r => r.n) : [1], backgroundColor: rows.length ? rows.map((r, i) => colors[i % colors.length]) : [C.line], borderWidth: 3, borderColor: "#fff" }] },
    options: { maintainAspectRatio: false, cutout: "68%", plugins: { legend: { position: "bottom" }, title: { display: true, text: title, font: { family: "Jost", size: 14, weight: 600 }, color: "#231F20" } } },
  });
  doughnut($("#chTransport"), s.by_transport, "transport", TRANSPORT, [C.red, C.navy, C.sage], "Por transporte");
  doughnut($("#chLang"), s.by_language, "language", LANG, ["#2B5797", C.green], "Por linguagem");
  chart($("#chTop"), {
    type: "bar",
    data: { labels: s.top_scripts.map(x => x.name.length > 34 ? x.name.slice(0, 33) + "…" : x.name),
            datasets: [{ data: s.top_scripts.map(x => x.n), backgroundColor: [C.red, "#EA3346", "#EF6070", "#F48D98", "#F8B6BD", "#FBD9DC"], borderRadius: 6, barThickness: 18 }] },
    options: { indexAxis: "y", maintainAspectRatio: false, plugins: { legend: { display: false } },
               scales: { x: { beginAtZero: true, ticks: { precision: 0 }, grid: { color: C.line } }, y: { grid: { display: false } } } },
  });
  $("#recent").innerHTML = jobsTable(jobs.slice(0, 7), false);
}

function jobsTable(jobs, actions) {
  if (!jobs.length) return `<div class="empty"><svg viewBox="0 0 24 24" fill="none" stroke-width="1.6"><polyline points="4 17 10 11 4 5"/><line x1="12" y1="19" x2="20" y2="19"/></svg><p>Nenhuma execução ainda.<br><a href="#/executar">Criar a primeira</a></p></div>`;
  return `<table class="tbl"><thead><tr><th>Execução</th><th>Hosts</th><th>Resultado</th><th>Status</th><th>Início</th><th>Duração</th>${actions ? "<th></th>" : ""}</tr></thead><tbody>` +
    jobs.map(j => {
      const tot = j.total || 0, ok = j.success || 0, bad = j.failed || 0;
      const dur = j.finished_at && j.started_at ? j.finished_at - j.started_at : null;
      return `<tr class="click" data-job="${j.id}">
        <td><div class="row" style="gap:8px">${langTag(j.language)}<b>${esc(j.name)}</b></div><div class="muted" style="font-size:12px;margin-top:2px"><span class="tag-tr">${TRANSPORT[j.transport]}</span> · ${esc(j.created_by || "")}</div></td>
        <td class="mono">${tot}</td>
        <td><div class="mini-bar" title="${ok} sucesso · ${bad} falha"><i style="width:${tot ? ok / tot * 100 : 0}%;background:${C.green}"></i><i style="width:${tot ? bad / tot * 100 : 0}%;background:${C.red}"></i></div><div class="muted" style="font-size:12px">${ok}/${tot} ok</div></td>
        <td>${pill(j.status)}</td><td class="muted">${fmtDate(j.created_at)}</td><td class="mono">${fmtDur(dur)}</td>
        ${actions ? `<td style="text-align:right"><button class="btn btn-sm btn-ghost" data-del="${j.id}" title="Excluir">✕</button></td>` : ""}
      </tr>`;
    }).join("") + "</tbody></table>";
}
document.addEventListener("click", e => {
  const del = e.target.closest("[data-del]");
  if (del) {
    e.stopPropagation();
    if (!confirm("Excluir esta execução e seus logs?")) return;
    api(`/api/jobs/${del.dataset.del}`, { method: "DELETE" }).then(() => { toast("Execução excluída"); route(); }).catch(err => toast(err.message, true));
    return;
  }
  const tr = e.target.closest("tr[data-job]");
  if (tr) location.hash = `#/job/${tr.dataset.job}`;
});

// ================================================================== HISTÓRICO
async function viewHistory(v) {
  v.innerHTML = `<div class="card"><div class="card-h"><h3>Todas as execuções</h3><span class="spacer"></span>
    <div class="seg" id="hf"><button class="on" data-f="">Todas</button><button data-f="running">Em andamento</button><button data-f="powershell">PowerShell</button><button data-f="shell">Shell</button></div>
    <a class="btn btn-primary btn-sm" href="#/executar">+ Nova</a></div><div id="htbl"></div></div>`;
  const jobs = await api("/api/jobs");
  const draw = f => { $("#htbl").innerHTML = jobsTable(jobs.filter(j => !f || j.status === f || j.language === f), true); };
  $("#hf").onclick = e => { const b = e.target.closest("button"); if (!b) return; $$("#hf button").forEach(x => x.classList.toggle("on", x === b)); draw(b.dataset.f); };
  draw("");
  const live = jobs.filter(j => j.status === "running").length;
  $("#liveBadge").textContent = live; $("#liveBadge").classList.toggle("hidden", !live);
}

// ================================================================== NOVA EXECUÇÃO
const DEFAULT_DRAFT = {
  name: "Demonstração de execução", language: "powershell", transport: "winrm", targets: "", username: "", domain: "",
  script: "", winrm: { auth: "ntlm", https: false, port: "" }, ssh: { port: "", sudo: false },
  concurrency: 10, timeout: 300, autoAnalyze: true,
};
let draft = Object.assign(structuredClone(DEFAULT_DRAFT), store.get("draft", {}));
let secrets = { password: "", private_key: "", key_passphrase: "" }; // só em memória, nunca persistido
let scriptsCache = null;

async function loadScripts(force) {
  if (!scriptsCache || force) scriptsCache = await api("/api/scripts");
  return scriptsCache;
}

const ipToInt = ip => ip.split(".").reduce((a, o) => a * 256 + (+o), 0);
const isIp = s => /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.test(s) && s.split(".").every(o => +o <= 255);

async function viewExecute(v) {
  const scripts = await loadScripts();
  if (!draft.script) {
    const demo = scripts.find(s => s.language === draft.language && s.file?.startsWith("demo"));
    draft.script = demo?.content || "";
  }
  v.innerHTML = `
  <div class="grid g-main">
    <div class="stack" style="min-width:0">
      <div class="card editor-card">
        <div class="card-h" style="flex-wrap:wrap;gap:12px">
          <input class="input" id="jName" style="max-width:280px;font-weight:600" placeholder="Nome da execução">
          <div class="seg" id="langSeg"><button data-l="powershell"><span class="lang-ps">❯_</span> PowerShell</button><button data-l="shell"><span class="lang-sh">$_</span> Shell</button></div>
          <span class="spacer"></span>
          <select class="input" id="tplSel" style="max-width:250px"></select>
          <button class="btn btn-sm" id="saveScript" title="Salvar na biblioteca">Salvar</button>
        </div>
        <div class="editor-wrap"><textarea id="code"></textarea></div>
      </div>

      <div class="card sandbox" id="sandbox">
        <div class="card-h" style="flex-wrap:wrap">
          <span class="sb-icon">⌘</span><h3>Sandbox · análise de código</h3>
          <span class="muted" style="font-size:12.5px">sintaxe, lint e indentação — nada é executado</span>
          <span class="spacer"></span>
          <label class="check" style="font-size:13px"><input type="checkbox" id="autoAn"> análise automática</label>
          <button class="btn btn-sm" id="fixIndent" disabled>Corrigir indentação</button>
          <button class="btn btn-sm btn-dark" id="runAn">Analisar</button>
        </div>
        <div class="sb-summary" id="sbSum"><span class="muted">Clique em <b>Analisar</b> ou edite o script com a análise automática ligada.</span></div>
        <div class="sb-list" id="sbList"></div>
      </div>
    </div>

    <div class="stack">
      <div class="card">
        <div class="card-h"><span class="step">1</span><h3>Destino</h3></div>
        <div class="card-b stack">
          <div class="field"><label>Transporte</label>
            <div class="seg full" id="trSeg"><button data-t="winrm">WinRM</button><button data-t="ssh">SSH</button><button data-t="local">Local</button></div>
            <div class="hint" id="trHint"></div></div>
          <div id="tgtBox" class="stack">
            <div class="field"><label>Range de IP</label>
              <div class="range-row">
                <input class="input mono" id="rStart" placeholder="início  10.10.1.10">
                <span class="muted">até</span>
                <input class="input mono" id="rEnd" placeholder="fim  10.10.1.80">
                <button class="btn btn-sm" id="rAdd" title="Adicionar faixa">+ Faixa</button>
              </div>
              <div class="range-row" style="margin-top:8px">
                <input class="input mono" id="rCidr" placeholder="ou rede CIDR  10.10.2.0/24">
                <button class="btn btn-sm" id="cAdd">+ CIDR</button>
              </div>
              <div class="hint" id="rHint">Faixas e redes são somadas à lista abaixo.</div>
            </div>
            <div class="field"><label>Lista de alvos <span class="muted" style="font-weight:400">— IP, hostname, host:porta, CIDR ou faixa (uma por linha)</span></label>
              <textarea class="input" id="targets" rows="4" placeholder="ESTACAO-RH-01&#10;10.10.1.10-10.10.1.80&#10;10.10.2.0/24"></textarea>
              <div class="row" style="margin-top:8px"><b id="tgtCount" class="mono" style="font-size:13px">0 alvos</b><span class="spacer grow"></span><button class="btn btn-sm" id="probeBtn">Testar portas</button><button class="btn btn-sm btn-ghost" id="clearTg">Limpar</button></div>
              <div class="chips" id="tgtChips" style="margin-top:8px;max-height:84px;overflow:auto"></div></div>
          </div>
        </div>
      </div>

      <div class="card" id="credCard">
        <div class="card-h"><span class="step">2</span><h3>Credenciais da execução</h3><span class="spacer"></span><span class="lock" title="A senha fica só na memória do navegador e do job; nunca é gravada.">🔒 não armazenada</span></div>
        <div class="card-b stack">
          <div class="row">
            <div class="field" style="width:38%" id="domBox"><label>Domínio</label><input class="input" id="cDom" placeholder="VENOSAN ou . (local)" autocomplete="off"></div>
            <div class="field grow"><label>Usuário</label><input class="input" id="cUser" autocomplete="off" placeholder="administrador"></div>
          </div>
          <div class="field"><label>Senha</label>
            <div class="pw"><input class="input" id="cPass" type="password" autocomplete="new-password" placeholder="senha da conta de serviço"><button class="btn btn-sm btn-ghost" id="pwEye" type="button">mostrar</button></div>
            <div class="hint" id="credPreview"></div></div>
          <div id="winrmOpts" class="row">
            <div class="field grow"><label>Autenticação</label><select class="input" id="wAuth"><option value="ntlm">NTLM</option><option value="kerberos">Kerberos</option><option value="basic">Basic</option><option value="credssp">CredSSP</option></select></div>
            <div class="field" style="width:100px"><label>Porta</label><input class="input" id="wPort" placeholder="5985"></div>
            <label class="check" style="margin-top:22px"><input type="checkbox" id="wHttps"> HTTPS</label></div>
          <div id="sshOpts" class="stack">
            <div class="row"><div class="field" style="width:100px"><label>Porta</label><input class="input" id="sPort" placeholder="22"></div>
              <label class="check" style="margin-top:22px"><input type="checkbox" id="sSudo"> Executar com sudo</label></div>
            <details><summary class="muted" style="cursor:pointer;font-size:13px">Chave privada SSH (opcional)</summary>
              <textarea class="input" id="sKey" rows="4" style="margin-top:8px" placeholder="-----BEGIN OPENSSH PRIVATE KEY-----"></textarea>
              <input class="input" id="sKeyPass" type="password" style="margin-top:8px" placeholder="Passphrase da chave (se houver)"></details>
          </div>
        </div>
      </div>

      <div class="card">
        <div class="card-h"><span class="step">3</span><h3>Execução</h3></div>
        <div class="card-b stack">
          <div class="row" style="gap:18px">
            <div class="field grow"><label>Concorrência: <b id="concV"></b> hosts simultâneos</label><input type="range" id="conc" min="1" max="${ME.max_concurrency}"></div>
            <div class="field" style="width:110px"><label>Timeout (s)</label><input class="input" id="tmo" type="number" min="5" max="7200"></div>
          </div>
          <button class="btn btn-primary btn-lg btn-block" id="runBtn"><svg viewBox="0 0 24 24" fill="currentColor"><path d="M8 5v14l11-7z"/></svg>Executar agora</button>
          <div class="hint" style="text-align:center">O script passa pela sandbox antes de ser enviado.</div>
        </div>
      </div>
    </div>
  </div>`;

  const persist = () => { const { ...d } = draft; store.set("draft", d); };
  const cm = CodeMirror.fromTextArea($("#code"), { lineNumbers: true, styleActiveLine: true, indentUnit: 4, tabSize: 4,
    gutters: ["CodeMirror-lint", "CodeMirror-linenumbers"], mode: draft.language === "powershell" ? "powershell" : "shell" });
  cm.setValue(draft.script);

  const bind = (sel, getter, setter) => { const el = $(sel); setter(el); const h = () => { getter(el); persist(); }; el.addEventListener("input", h); el.addEventListener("change", h); };
  bind("#jName", el => draft.name = el.value, el => el.value = draft.name);
  bind("#targets", el => { draft.targets = el.value; countTargets(); }, el => el.value = draft.targets);
  bind("#cDom", el => { draft.domain = el.value; credPreview(); }, el => el.value = draft.domain || "");
  bind("#cUser", el => { draft.username = el.value; credPreview(); }, el => el.value = draft.username);
  bind("#cPass", el => secrets.password = el.value, el => el.value = secrets.password);
  bind("#wAuth", el => draft.winrm.auth = el.value, el => el.value = draft.winrm.auth);
  bind("#wPort", el => draft.winrm.port = el.value, el => el.value = draft.winrm.port);
  bind("#wHttps", el => draft.winrm.https = el.checked, el => el.checked = draft.winrm.https);
  bind("#sPort", el => draft.ssh.port = el.value, el => el.value = draft.ssh.port);
  bind("#sSudo", el => draft.ssh.sudo = el.checked, el => el.checked = draft.ssh.sudo);
  bind("#sKey", el => secrets.private_key = el.value, el => el.value = secrets.private_key);
  bind("#sKeyPass", el => secrets.key_passphrase = el.value, el => el.value = secrets.key_passphrase);
  bind("#tmo", el => draft.timeout = +el.value, el => el.value = draft.timeout);
  bind("#conc", el => { draft.concurrency = +el.value; $("#concV").textContent = el.value; }, el => { el.value = draft.concurrency; $("#concV").textContent = draft.concurrency; });
  bind("#autoAn", el => draft.autoAnalyze = el.checked, el => el.checked = draft.autoAnalyze !== false);
  $("#pwEye").onclick = () => { const p = $("#cPass"); p.type = p.type === "password" ? "text" : "password"; $("#pwEye").textContent = p.type === "password" ? "mostrar" : "ocultar"; };

  // ---------- credenciais
  const fullUser = () => {
    const u = (draft.username || "").trim(), d = (draft.domain || "").trim();
    if (!u) return "";
    if (draft.transport !== "winrm" || !d || u.includes("\\") || u.includes("@")) return u;
    return `${d}\\${u}`;
  };
  function credPreview() {
    const u = fullUser();
    $("#credPreview").innerHTML = u ? `Conectará como <b class="mono">${esc(u)}</b>${draft.transport === "winrm" ? ` via ${draft.winrm.auth.toUpperCase()}` : ""}` : "";
  }

  // ---------- alvos e range
  let cntTimer;
  function countTargets() {
    clearTimeout(cntTimer);
    cntTimer = setTimeout(async () => {
      if (!draft.targets.trim()) { $("#tgtCount").textContent = "0 alvos"; $("#tgtChips").innerHTML = ""; return; }
      try {
        const r = await api("/api/targets/expand", { body: { text: draft.targets } });
        $("#tgtCount").textContent = `${r.count} alvo(s)`;
        $("#tgtChips").innerHTML = r.hosts.slice(0, 200).map(h => `<span class="chip">${esc(h)}</span>`).join("") +
          (r.count > 200 ? `<span class="chip">+${r.count - 200}</span>` : "") + r.invalid.map(h => `<span class="chip bad" title="inválido">${esc(h)}</span>`).join("");
      } catch { /* sessão */ }
    }, 350);
  }
  const addTarget = line => {
    const cur = $("#targets").value.trim();
    $("#targets").value = (cur ? cur + "\n" : "") + line;
    draft.targets = $("#targets").value; persist(); countTargets();
  };
  const rangeHint = () => {
    const a = $("#rStart").value.trim(), b = $("#rEnd").value.trim();
    if (isIp(a) && isIp(b)) {
      const n = ipToInt(b) - ipToInt(a) + 1;
      $("#rHint").innerHTML = n > 0 ? `Faixa com <b>${n}</b> endereço(s).` : `<span style="color:var(--red)">O IP final precisa ser maior que o inicial.</span>`;
    } else $("#rHint").textContent = "Faixas e redes são somadas à lista abaixo.";
  };
  $("#rStart").oninput = () => {
    const a = $("#rStart").value.trim();
    if (isIp(a) && !$("#rEnd").value) $("#rEnd").placeholder = `fim  ${a.split(".").slice(0, 3).join(".")}.254`;
    rangeHint();
  };
  $("#rEnd").oninput = rangeHint;
  $("#rAdd").onclick = () => {
    const a = $("#rStart").value.trim(); let b = $("#rEnd").value.trim();
    if (/^\d{1,3}$/.test(b) && isIp(a)) b = a.split(".").slice(0, 3).join(".") + "." + b;
    if (!isIp(a) || !isIp(b)) return toast("Informe IP inicial e final válidos", true);
    if (ipToInt(b) < ipToInt(a)) return toast("O IP final precisa ser maior que o inicial", true);
    if (ipToInt(b) - ipToInt(a) + 1 > ME.max_targets) return toast(`Faixa maior que o limite de ${ME.max_targets} alvos`, true);
    addTarget(`${a}-${b}`); $("#rStart").value = ""; $("#rEnd").value = ""; rangeHint();
  };
  $("#cAdd").onclick = () => {
    const c = $("#rCidr").value.trim();
    const m = c.match(/^(.+)\/(\d{1,2})$/);
    if (!m || !isIp(m[1]) || +m[2] > 32 || +m[2] < 16) return toast("CIDR inválido (aceito de /16 a /32)", true);
    addTarget(c); $("#rCidr").value = "";
  };
  $("#clearTg").onclick = () => { $("#targets").value = ""; draft.targets = ""; persist(); countTargets(); };

  // ---------- sandbox
  let marks = [], lastAnalysis = null, anTimer, anSeq = 0;
  const SEV_ICON = { error: "✖", warning: "▲", info: "●" };
  const clearMarks = () => { marks.forEach(m => m.clear?.()); marks = []; cm.clearGutter("CodeMirror-lint"); cm.eachLine(l => { cm.removeLineClass(l, "background", "cm-line-error"); cm.removeLineClass(l, "background", "cm-line-warn"); }); };
  async function runAnalysis(silent) {
    const seq = ++anSeq;
    $("#runAn").disabled = true;
    if (!silent) $("#sbSum").innerHTML = `<span class="muted">Analisando…</span>`;
    try {
      const r = await api("/api/analyze", { body: { language: draft.language, script: cm.getValue() } });
      if (seq !== anSeq) return r;
      lastAnalysis = r; renderAnalysis(r); return r;
    } catch (err) { if (!silent) toast(err.message, true); return null; }
    finally { $("#runAn").disabled = false; }
  }
  function renderAnalysis(r) {
    clearMarks();
    const byLine = {};
    r.issues.forEach(i => { const cur = byLine[i.line]; if (!cur || SEV_ORDER[i.severity] < SEV_ORDER[cur]) byLine[i.line] = i.severity; });
    Object.entries(byLine).forEach(([ln, sev]) => {
      const el = document.createElement("div"); el.className = `lint-mark ${sev}`; el.textContent = SEV_ICON[sev];
      el.title = r.issues.filter(i => i.line === +ln).map(i => `${i.rule}: ${i.message}`).join("\n");
      cm.setGutterMarker(+ln - 1, "CodeMirror-lint", el);
      if (sev !== "info") cm.addLineClass(+ln - 1, "background", sev === "error" ? "cm-line-error" : "cm-line-warn");
    });
    const s = r.summary;
    const tools = Object.entries({ pwsh_parser: "Parser PowerShell", psscriptanalyzer: "PSScriptAnalyzer", bash_n: "bash -n", shellcheck: "ShellCheck", indent: "Indentação" })
      .filter(([k]) => k in r.tools).map(([k, l]) => `<span class="tool ${r.tools[k] ? "on" : "off"}" title="${r.tools[k] ? "ativo" : "indisponível no servidor"}">${l}</span>`).join("");
    const verdict = s.error ? `<span class="verdict bad">✖ ${s.error} erro(s) — corrija antes de executar</span>`
      : s.warning ? `<span class="verdict warn">▲ Sintaxe válida, ${s.warning} aviso(s)</span>` : `<span class="verdict ok">✔ Nenhum problema encontrado</span>`;
    $("#sbSum").innerHTML = `${verdict}<span class="cnt e">${s.error}</span><span class="cnt w">${s.warning}</span><span class="cnt i">${s.info}</span><span class="spacer grow"></span>${tools}`;
    $("#sbList").innerHTML = r.issues.slice(0, 300).map((i, k) => `<div class="sb-item ${i.severity}" data-k="${k}">
        <span class="sev">${SEV_ICON[i.severity]}</span><span class="pos mono">L${i.line}:${i.col}</span>
        <span class="msg">${esc(i.message)}</span><span class="rule mono">${esc(i.source)} · ${esc(i.rule)}</span></div>`).join("");
    $("#fixIndent").disabled = !r.fixed_indentation || s.error > 0;
    $("#fixIndent").title = s.error ? "Corrija os erros de sintaxe primeiro — a estrutura do script não é confiável" : (r.fixed_indentation ? "Reindenta pelo nível dos blocos (Ctrl+Z desfaz)" : "Indentação já está consistente");
    $("#sandbox").classList.toggle("has-err", !!s.error);
  }
  const SEV_ORDER = { error: 0, warning: 1, info: 2 };
  $("#sbList").onclick = e => {
    const it = e.target.closest(".sb-item"); if (!it) return;
    const i = lastAnalysis.issues[+it.dataset.k];
    cm.focus(); cm.setCursor({ line: i.line - 1, ch: Math.max(0, i.col - 1) });
    cm.scrollIntoView({ line: i.line - 1, ch: 0 }, 120);
  };
  $("#runAn").onclick = () => runAnalysis(false);
  $("#fixIndent").onclick = () => {
    if (!lastAnalysis?.fixed_indentation) return;
    const cur = cm.getCursor();
    cm.operation(() => cm.setValue(lastAnalysis.fixed_indentation));
    cm.setCursor(cur);
    toast("Indentação corrigida — Ctrl+Z desfaz");
    runAnalysis(true);
  };
  cm.on("change", () => {
    draft.script = cm.getValue(); persist();
    if ($("#autoAn").checked) { clearTimeout(anTimer); anTimer = setTimeout(() => runAnalysis(true), 900); }
  });

  // ---------- linguagem, transporte e modelos
  const fillTemplates = () => {
    const list = scripts.filter(s => s.language === draft.language);
    const groups = {};
    list.forEach(s => (groups[s.category] ||= []).push(s));
    $("#tplSel").innerHTML = `<option value="">Carregar modelo…</option>` +
      Object.entries(groups).map(([g, arr]) => `<optgroup label="${esc(g)}">${arr.map(s => `<option value="${s.id}">${esc(s.name)}</option>`).join("")}</optgroup>`).join("");
  };
  const syncUI = () => {
    $$("#langSeg button").forEach(b => b.classList.toggle("on", b.dataset.l === draft.language));
    $$("#trSeg button").forEach(b => { b.classList.toggle("on", b.dataset.t === draft.transport); if (b.dataset.t === "local") b.disabled = !ME.allow_local; });
    const t = draft.transport;
    $("#tgtBox").classList.toggle("hidden", t === "local");
    $("#credCard").classList.toggle("hidden", t === "local");
    $("#winrmOpts").classList.toggle("hidden", t !== "winrm");
    $("#sshOpts").classList.toggle("hidden", t !== "ssh");
    $("#domBox").classList.toggle("hidden", t !== "winrm");
    $("#trHint").innerHTML = {
      winrm: "Windows via WinRM (5985/5986). O script roda em <b>powershell.exe</b> no destino.",
      ssh: draft.language === "powershell" ? "Linux com OpenSSH e <b>pwsh</b> instalado no destino." : "Linux/Unix via SSH — script enviado para <b>bash -s</b> no destino.",
      local: "Executa no próprio servidor do Runner (testes, automações de API, AWS CLI).",
    }[t];
    cm.setOption("mode", draft.language === "powershell" ? "powershell" : "shell");
    cm.setOption("indentUnit", draft.language === "powershell" ? 4 : 2);
    fillTemplates(); credPreview();
  };
  $("#langSeg").onclick = e => {
    const b = e.target.closest("button"); if (!b || b.dataset.l === draft.language) return;
    draft.language = b.dataset.l;
    if (draft.transport !== "local") draft.transport = draft.language === "powershell" ? "winrm" : "ssh";
    const demo = scripts.find(s => s.language === draft.language && s.file?.startsWith("demo"));
    if (demo && (!cm.getValue().trim() || confirm("Trocar a linguagem e carregar o script de demonstração? O conteúdo atual do editor será substituído."))) {
      cm.setValue(demo.content); draft.name = demo.name; $("#jName").value = demo.name;
    }
    persist(); syncUI(); runAnalysis(true);
  };
  $("#trSeg").onclick = e => { const b = e.target.closest("button"); if (!b || b.disabled) return; draft.transport = b.dataset.t; persist(); syncUI(); };
  $("#tplSel").onchange = e => {
    const s = scripts.find(x => x.id === e.target.value); if (!s) return;
    cm.setValue(s.content); draft.name = s.name; $("#jName").value = s.name; persist();
    e.target.value = ""; toast(`Modelo carregado: ${s.name}`);
  };
  $("#saveScript").onclick = async () => {
    const name = prompt("Nome do script na biblioteca:", draft.name); if (!name) return;
    try { await api("/api/scripts", { body: { name, language: draft.language, description: "", content: cm.getValue() } }); scriptsCache = null; toast("Script salvo na biblioteca"); }
    catch (err) { toast(err.message, true); }
  };
  $("#probeBtn").onclick = () => {
    store.set("probe", { text: draft.targets, port: draft.transport === "ssh" ? (+draft.ssh.port || 22) : (+draft.winrm.port || (draft.winrm.https ? 5986 : 5985)) });
    location.hash = "#/rede";
  };

  // ---------- executar (com portão da sandbox)
  $("#runBtn").onclick = async () => {
    const t = draft.transport;
    if (t !== "local" && !draft.targets.trim()) return toast("Informe ao menos um alvo (range de IP ou lista)", true);
    if (t === "winrm" && (!draft.username || !secrets.password)) { $("#cUser").focus(); return toast("Informe usuário e senha nas credenciais da execução", true); }
    $("#runBtn").disabled = true;
    const r = await runAnalysis(false);
    if (r?.summary.error && !confirm(`A sandbox encontrou ${r.summary.error} erro(s) de sintaxe/estrutura.\nO script provavelmente vai falhar em todos os hosts.\n\nExecutar mesmo assim?`)) { $("#runBtn").disabled = false; $("#sandbox").scrollIntoView({ behavior: "smooth" }); return; }
    const options = { concurrency: draft.concurrency, timeout: draft.timeout };
    if (t === "winrm") Object.assign(options, { auth: draft.winrm.auth, https: draft.winrm.https, port: draft.winrm.port ? +draft.winrm.port : undefined });
    if (t === "ssh") Object.assign(options, { sudo: draft.ssh.sudo, port: draft.ssh.port ? +draft.ssh.port : undefined });
    const credentials = { username: fullUser(), password: secrets.password, private_key: secrets.private_key, key_passphrase: secrets.key_passphrase };
    try {
      const j = await api("/api/jobs", { body: { name: draft.name || "Execução ad-hoc", language: draft.language, transport: t, script: cm.getValue(), targets: draft.targets, credentials, options } });
      toast(`Execução iniciada em ${j.targets.length} host(s)`);
      location.hash = `#/job/${j.id}`;
    } catch (err) { toast(err.message, true); $("#runBtn").disabled = false; }
  };

  syncUI(); countTargets();
  setTimeout(() => { cm.refresh(); if (draft.autoAnalyze !== false) runAnalysis(true); }, 0);
}

// ================================================================== ACOMPANHAMENTO DO JOB
async function viewJob(v, jobId) {
  v.innerHTML = `
  <div class="card card-b">
    <div class="run-head">
      <div><div class="row" style="gap:10px"><span id="jLang"></span><h2 id="jName">Carregando…</h2><span id="jStatus"></span></div>
        <div class="muted" style="font-size:13px;margin-top:4px" id="jMeta"></div></div>
      <span class="spacer" style="flex:1"></span>
      <button class="btn btn-sm" id="rerun">Reexecutar</button>
      <a class="btn btn-sm" id="expCsv">CSV</a><a class="btn btn-sm" id="expJson">JSON</a>
      <button class="btn btn-sm btn-dark hidden" id="cancelBtn">Cancelar</button>
    </div>
    <div class="progress" style="margin:18px 0 14px" id="prog"></div>
    <div class="counters" id="counters"></div>
  </div>

  <div class="grid g-3" style="margin-top:18px">
    <div class="card"><div class="card-h"><h3>Status dos hosts</h3></div><div class="card-b"><div class="chart-box"><canvas id="chStatus"></canvas></div></div></div>
    <div class="card"><div class="card-h"><h3>Duração por host</h3></div><div class="card-b"><div class="chart-box"><canvas id="chDur"></canvas></div></div></div>
    <div class="card"><div class="card-h"><h3>Linha do tempo</h3></div><div class="card-b"><div class="chart-box"><canvas id="chTime"></canvas></div></div></div>
  </div>

  <div class="exec-grid" style="margin-top:18px">
    <div class="card" style="overflow:hidden">
      <div class="card-h"><h3>Hosts</h3><span class="spacer"></span><select class="input" id="hFilter" style="width:auto;padding:4px 8px;font-size:13px"><option value="">Todos</option>${ST_ORDER.map(s => `<option value="${s}">${ST[s].t}</option>`).join("")}</select></div>
      <div class="host sel" data-h="*"><span class="sdot" style="background:${C.red}"></span><span class="name" style="font-family:var(--font);font-weight:600">Todos os hosts</span><span class="dur" id="allLines"></span></div>
      <div class="hostlist" id="hosts"></div>
    </div>
    <div class="term">
      <div class="term-h"><span class="lights"><i style="background:#E50019"></i><i style="background:#EDD29E"></i><i style="background:#6FAB72"></i></span>
        <span id="termTitle" class="mono">todos os hosts</span><span style="flex:1"></span>
        <input id="logSearch" placeholder="Filtrar log…">
        <label class="check"><input type="checkbox" id="onlyErr"> só erros</label>
        <label class="check"><input type="checkbox" id="autoScroll" checked> auto-scroll</label>
        <button class="btn btn-sm" id="copyLog">Copiar</button></div>
      <div class="term-body" id="term"></div>
      <div class="term-foot"><span id="tfLines">0 linhas</span><span id="tfElapsed"></span><span style="flex:1"></span><span id="tfWs">conectando…</span></div>
    </div>
  </div>`;

  const S = { job: null, results: new Map(), logs: [], sel: "*", search: "", onlyErr: false, colors: new Map(), maxTs: new Map(), dirty: true, ended: false };
  const hostColor = h => { if (!S.colors.has(h)) S.colors.set(h, HOST_COLORS[S.colors.size % HOST_COLORS.length]); return S.colors.get(h); };
  const term = $("#term");

  $("#expCsv").href = `/api/jobs/${jobId}/export?fmt=csv`;
  $("#expJson").href = `/api/jobs/${jobId}/export?fmt=json`;
  $("#cancelBtn").onclick = async () => { if (!confirm("Cancelar a execução? Hosts em andamento serão interrompidos.")) return; try { await api(`/api/jobs/${jobId}/cancel`, { method: "POST" }); toast("Cancelamento solicitado"); } catch (e) { toast(e.message, true); } };
  $("#rerun").onclick = async () => {
    const d = await api(`/api/jobs/${jobId}`);
    Object.assign(draft, { name: d.job.name, language: d.job.language, transport: d.job.transport, script: d.job.script, targets: d.job.targets.join("\n") });
    store.set("draft", { ...draft }); location.hash = "#/executar"; toast("Script e alvos carregados — confirme as credenciais");
  };

  // ---------- renderização do terminal
  const matches = l => (S.sel === "*" || l.host === S.sel) && (!S.onlyErr || l.stream !== "stdout") && (!S.search || l.line.toLowerCase().includes(S.search));
  const lineEl = l => {
    const d = document.createElement("div");
    const err = l.stream === "system" && /^✖/.test(l.line);
    d.className = `ln ${l.stream}${err ? " err" : ""}`;
    let tx = esc(l.line);
    if (S.search) tx = tx.replace(new RegExp(S.search.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "gi"), m => `<mark>${m}</mark>`);
    d.innerHTML = `<span class="ts">${fmtTime(l.ts)}</span>${S.sel === "*" ? `<span class="hp" style="color:${hostColor(l.host)}">${esc(l.host)}</span>` : ""}<span class="tx">${tx || " "}</span>`;
    return d;
  };
  const MAX_DOM = 4000;
  const redrawTerm = () => {
    term.innerHTML = "";
    const rows = S.logs.filter(matches).slice(-MAX_DOM);
    const frag = document.createDocumentFragment();
    rows.forEach(l => frag.appendChild(lineEl(l)));
    term.appendChild(frag);
    if (!rows.length) term.innerHTML = `<div class="ln system"><span class="tx" style="color:#5D6482">— sem linhas para exibir —</span></div>`;
    scrollEnd();
  };
  let pending = [];
  const appendLine = l => { if (matches(l)) pending.push(l); };
  const scrollEnd = () => { if ($("#autoScroll")?.checked) term.scrollTop = term.scrollHeight; };

  // ---------- hosts / contadores / gráficos
  const counts = () => { const c = {}; for (const r of S.results.values()) c[r.status] = (c[r.status] || 0) + 1; return c; };
  const drawHosts = () => {
    const f = $("#hFilter").value;
    const lines = {}; for (const l of S.logs) lines[l.host] = (lines[l.host] || 0) + 1;
    $("#hosts").innerHTML = [...S.results.values()].filter(r => !f || r.status === f).map(r => {
      const dur = r.started_at ? ((r.finished_at || Date.now() / 1000) - r.started_at) : null;
      return `<div class="host${S.sel === r.host ? " sel" : ""}" data-h="${esc(r.host)}" title="${esc(r.error || ST[r.status]?.t || "")}"><span class="sdot ${r.status}"></span><span class="name">${esc(r.host)}</span>
        <span class="dur">${r.exit_code != null ? `rc=${r.exit_code} · ` : ""}${dur != null ? fmtDur(dur) : ""}</span></div>`;
    }).join("") || `<div class="empty" style="padding:24px">Nenhum host neste filtro</div>`;
    $("#allLines").textContent = S.logs.length + " linhas";
    $(".host[data-h='*']").classList.toggle("sel", S.sel === "*");
  };
  const drawHead = () => {
    const j = S.job; if (!j) return;
    const c = counts(), total = S.results.size || 1;
    $("#jName").textContent = j.name;
    $("#jLang").innerHTML = langTag(j.language);
    $("#jStatus").innerHTML = pill(j.status);
    $("#jMeta").innerHTML = `<span class="tag-tr">${TRANSPORT[j.transport]}</span> · ${S.results.size} host(s) · concorrência ${j.options?.concurrency || 10} · timeout ${j.options?.timeout || 300}s · por ${esc(j.created_by || "")} em ${fmtDate(j.created_at)}`;
    $("#prog").innerHTML = ST_ORDER.filter(s => c[s]).map(s => `<i style="width:${c[s] / total * 100}%;background:${ST[s].c}" title="${ST[s].t}: ${c[s]}"></i>`).join("");
    const done = (c.success || 0) + (c.failed || 0) + (c.error || 0) + (c.timeout || 0) + (c.unreachable || 0) + (c.cancelled || 0) + (c.interrupted || 0);
    $("#counters").innerHTML = `<div><b>${Math.round(done / total * 100)}%</b><span class="muted">concluído</span></div>` +
      ST_ORDER.filter(s => c[s]).map(s => `<div><b style="color:${ST[s].c}">${c[s]}</b><span class="muted">${ST[s].t}</span></div>`).join("");
    $("#cancelBtn").classList.toggle("hidden", !["running", "queued"].includes(j.status));
  };

  const chStatus = chart($("#chStatus"), { type: "doughnut", data: { labels: [], datasets: [{ data: [], backgroundColor: [], borderWidth: 3, borderColor: "#fff" }] },
    options: { maintainAspectRatio: false, cutout: "66%", animation: { duration: 300 }, plugins: { legend: { position: "right" } } } });
  const chDur = chart($("#chDur"), { type: "bar", data: { labels: [], datasets: [{ data: [], backgroundColor: [], borderRadius: 4, barThickness: 10 }] },
    options: { indexAxis: "y", maintainAspectRatio: false, animation: { duration: 300 }, plugins: { legend: { display: false }, tooltip: { callbacks: { label: c => fmtDur(c.raw) } } },
      scales: { x: { beginAtZero: true, title: { display: true, text: "segundos" }, grid: { color: C.line } }, y: { grid: { display: false }, ticks: { font: { family: "Consolas, monospace", size: 11 } } } } } });
  const chTime = chart($("#chTime"), { type: "bar", data: { labels: [], datasets: [{ data: [], backgroundColor: [], borderRadius: 3, barThickness: 10, borderSkipped: false }] },
    options: { indexAxis: "y", maintainAspectRatio: false, animation: { duration: 300 }, plugins: { legend: { display: false }, tooltip: { callbacks: { label: c => `${fmtDur(c.raw[0])} → ${fmtDur(c.raw[1])}` } } },
      scales: { x: { beginAtZero: true, title: { display: true, text: "segundos desde o início" }, grid: { color: C.line } }, y: { grid: { display: false }, ticks: { font: { family: "Consolas, monospace", size: 11 } } } } } });

  const drawCharts = () => {
    const c = counts(), keys = ST_ORDER.filter(s => c[s]);
    chStatus.data.labels = keys.map(k => ST[k].t);
    chStatus.data.datasets[0].data = keys.map(k => c[k]);
    chStatus.data.datasets[0].backgroundColor = keys.map(k => ST[k].c);
    chStatus.update();
    const now = Date.now() / 1000;
    const rs = [...S.results.values()].filter(r => r.started_at);
    const top = rs.map(r => ({ r, d: (r.finished_at || now) - r.started_at })).sort((a, b) => b.d - a.d).slice(0, 25);
    chDur.data.labels = top.map(x => x.r.host);
    chDur.data.datasets[0].data = top.map(x => +x.d.toFixed(2));
    chDur.data.datasets[0].backgroundColor = top.map(x => ST[x.r.status]?.c || C.gray);
    chDur.update();
    const t0 = S.job?.started_at || Math.min(...rs.map(r => r.started_at), now);
    const tl = rs.sort((a, b) => a.started_at - b.started_at).slice(0, 25);
    chTime.data.labels = tl.map(r => r.host);
    chTime.data.datasets[0].data = tl.map(r => [+(r.started_at - t0).toFixed(2), +((r.finished_at || now) - t0).toFixed(2)]);
    chTime.data.datasets[0].backgroundColor = tl.map(r => ST[r.status]?.c || C.gray);
    chTime.update();
  };

  // ---------- eventos
  $("#hosts").parentElement.addEventListener("click", e => {
    const h = e.target.closest(".host"); if (!h) return;
    S.sel = h.dataset.h; $("#termTitle").textContent = S.sel === "*" ? "todos os hosts" : S.sel;
    drawHosts(); redrawTerm();
  });
  $("#hFilter").onchange = drawHosts;
  let st; $("#logSearch").oninput = e => { clearTimeout(st); st = setTimeout(() => { S.search = e.target.value.trim().toLowerCase(); redrawTerm(); }, 200); };
  $("#onlyErr").onchange = e => { S.onlyErr = e.target.checked; redrawTerm(); };
  $("#copyLog").onclick = () => {
    const txt = S.logs.filter(matches).map(l => `${fmtTime(l.ts)} ${S.sel === "*" ? l.host + " " : ""}[${l.stream}] ${l.line}`).join("\n");
    navigator.clipboard.writeText(txt).then(() => toast("Log copiado"), () => toast("Não foi possível copiar", true));
  };

  // ---------- WebSocket
  const proto = location.protocol === "https:" ? "wss" : "ws";
  const ws = new WebSocket(`${proto}://${location.host}/ws/jobs/${jobId}`);
  ws.onopen = () => { $("#tfWs").textContent = "● ao vivo"; $("#tfWs").style.color = "#9CD3A0"; };
  ws.onclose = ev => {
    if (ev.code === 4404) { v.innerHTML = `<div class="card empty">Execução não encontrada. <a href="#/historico">Voltar</a></div>`; return; }
    $("#tfWs").textContent = S.ended ? "■ finalizado" : "desconectado"; $("#tfWs").style.color = "";
    S.ended = true;
  };
  ws.onmessage = ev => {
    const m = JSON.parse(ev.data);
    if (m.type === "snapshot") {
      S.job = m.job;
      m.results.forEach(r => S.results.set(r.host, r));
      S.logs = m.logs;
      m.logs.forEach(l => S.maxTs.set(l.host, Math.max(S.maxTs.get(l.host) || 0, l.ts)));
      drawHead(); drawHosts(); redrawTerm(); drawCharts();
    } else if (m.type === "log") {
      if (m.ts <= (S.maxTs.get(m.host) || 0)) return; // já veio no snapshot
      S.logs.push(m); appendLine(m); S.dirty = true;
    } else if (m.type === "host") {
      const r = S.results.get(m.host) || { host: m.host };
      Object.assign(r, m); delete r.type; S.results.set(m.host, r); S.dirty = true;
    } else if (m.type === "job") {
      Object.assign(S.job, m); delete S.job.type; S.dirty = true;
      if (["done", "cancelled"].includes(m.status)) { toast(m.status === "done" ? "Execução concluída" : "Execução cancelada"); scriptsCache = null; }
    } else if (m.type === "eof") { S.ended = true; }
  };

  // ---------- loop de renderização (agrupa atualizações)
  let lastCharts = 0;
  const tick = setInterval(() => {
    if (pending.length) {
      const frag = document.createDocumentFragment();
      if (term.firstChild?.textContent?.startsWith("— sem linhas")) term.innerHTML = "";
      pending.forEach(l => frag.appendChild(lineEl(l)));
      pending = [];
      term.appendChild(frag);
      while (term.childNodes.length > MAX_DOM) term.removeChild(term.firstChild);
      scrollEnd();
    }
    $("#tfLines").textContent = `${S.logs.length} linhas`;
    if (S.job?.started_at) $("#tfElapsed").textContent = "⏱ " + fmtDur((S.job.finished_at || Date.now() / 1000) - S.job.started_at);
    const running = S.job && ["running", "queued"].includes(S.job.status);
    if (S.dirty || running) {
      drawHead(); drawHosts();
      S.chartsDirty = true;
      S.dirty = false;
    }
    if (S.chartsDirty && Date.now() - lastCharts > 900) { drawCharts(); lastCharts = Date.now(); S.chartsDirty = false; }
  }, 250);
  cleanup = () => { clearInterval(tick); try { ws.close(); } catch { /* noop */ } };
}

// ================================================================== BIBLIOTECA
async function viewLibrary(v) {
  const scripts = await loadScripts(true);
  const cats = [...new Set(scripts.map(s => s.category))];
  v.innerHTML = `<div class="row" style="margin-bottom:18px;flex-wrap:wrap">
      <div class="seg" id="lf"><button class="on" data-f="">Todos <small>${scripts.length}</small></button>${cats.map(c => `<button data-f="${esc(c)}">${esc(c)} <small>${scripts.filter(s => s.category === c).length}</small></button>`).join("")}</div>
      <input class="input" id="lq" placeholder="Buscar script…" style="max-width:260px">
      <span class="spacer grow"></span><a class="btn btn-primary" href="#/executar">+ Novo script</a></div>
    <div id="lib"></div>`;
  let f = "", q = "";
  const card = s => `<div class="card lib-card" data-s="${s.id}">
        <div class="row" style="gap:8px">${langTag(s.language)}<span class="muted" style="font-size:12px">${esc(s.category)}</span><span class="spacer grow"></span>
          ${s.builtin ? "" : `<button class="btn btn-sm btn-ghost" data-rm="${s.id}" title="Excluir">✕</button>`}</div>
        <h4>${esc(s.name)}</h4><p>${esc(s.description || "Sem descrição.")}</p>
        <div class="meta"><span class="mono">${esc(s.file || "")}</span><span class="spacer grow"></span>${s.content.split("\n").length} linhas · <b style="color:var(--red)">Usar →</b></div></div>`;
  const draw = () => {
    const list = scripts.filter(s => (!f || s.category === f) && (!q || (s.name + s.description + s.content).toLowerCase().includes(q)));
    const groups = {};
    list.forEach(s => (groups[s.category] ||= []).push(s));
    $("#lib").innerHTML = Object.entries(groups).map(([g, arr]) => `<div class="section-title"><h3>${esc(g)}</h3><span class="muted" style="font-size:13px">${arr.length} script(s)</span></div><div class="grid g-3">${arr.map(card).join("")}</div>`).join("")
      || `<div class="card empty">Nenhum script encontrado.</div>`;
  };
  $("#lf").onclick = e => { const b = e.target.closest("button"); if (!b) return; f = b.dataset.f; $$("#lf button").forEach(x => x.classList.toggle("on", x === b)); draw(); };
  $("#lq").oninput = e => { q = e.target.value.toLowerCase(); draw(); };
  $("#lib").onclick = async e => {
    const rm = e.target.closest("[data-rm]");
    if (rm) {
      e.stopPropagation();
      if (!confirm("Excluir este script da biblioteca?")) return;
      await api(`/api/scripts/${rm.dataset.rm.split(":")[1]}`, { method: "DELETE" });
      scriptsCache = null; toast("Script excluído"); return viewLibrary(v);
    }
    const c = e.target.closest("[data-s]"); if (!c) return;
    const s = scripts.find(x => x.id === c.dataset.s);
    Object.assign(draft, { script: s.content, name: s.name, language: s.language });
    if (draft.transport !== "local") draft.transport = s.language === "powershell" ? "winrm" : "ssh";
    store.set("draft", { ...draft }); location.hash = "#/executar";
  };
  draw();
}

// ================================================================== CONECTIVIDADE
async function viewNetwork(v) {
  const pre = store.get("probe", { text: draft.targets || "", port: 5985 });
  v.innerHTML = `<div class="grid g-main">
    <div class="card"><div class="card-h"><h3>Resultado</h3><span class="spacer"></span><span id="pSum" class="muted" style="font-size:13px"></span></div><div id="pRes"><div class="empty">Informe os alvos e clique em testar.</div></div></div>
    <div class="stack">
      <div class="card card-b stack">
        <div class="field"><label>Alvos</label><textarea class="input" id="pT" rows="7" placeholder="10.10.0.0/24&#10;srv-ad01"></textarea></div>
        <div class="field"><label>Porta</label><div class="row"><select class="input" id="pP">${PORT_PRESETS.map(([p, l]) => `<option value="${p}">${l}</option>`).join("")}<option value="custom">Outra…</option></select>
          <input class="input hidden" id="pC" type="number" style="width:110px" placeholder="porta"></div></div>
        <button class="btn btn-primary btn-block" id="pGo">Testar conectividade</button>
        <div class="hint muted" style="font-size:12.5px">Teste TCP feito a partir do servidor do Runner — é o mesmo caminho de rede que a execução usará.</div>
      </div>
      <div class="card"><div class="card-h"><h3>Latência (ms)</h3></div><div class="card-b"><div class="chart-box"><canvas id="chLat"></canvas></div></div></div>
    </div></div>`;
  $("#pT").value = pre.text;
  if (PORT_PRESETS.some(([p]) => p === +pre.port)) $("#pP").value = pre.port; else { $("#pP").value = "custom"; $("#pC").value = pre.port; $("#pC").classList.remove("hidden"); }
  $("#pP").onchange = e => $("#pC").classList.toggle("hidden", e.target.value !== "custom");
  const chLat = chart($("#chLat"), { type: "bar", data: { labels: [], datasets: [{ data: [], backgroundColor: [], borderRadius: 4 }] },
    options: { maintainAspectRatio: false, plugins: { legend: { display: false } }, scales: { x: { ticks: { display: false }, grid: { display: false } }, y: { beginAtZero: true, grid: { color: C.line } } } } });
  $("#pGo").onclick = async () => {
    const port = $("#pP").value === "custom" ? +$("#pC").value : +$("#pP").value;
    if (!port) return toast("Informe a porta", true);
    store.set("probe", { text: $("#pT").value, port });
    $("#pGo").disabled = true; $("#pRes").innerHTML = `<div class="empty">Testando…</div>`;
    try {
      const r = await api("/api/targets/probe", { body: { text: $("#pT").value, port } });
      const ok = r.results.filter(x => x.ok).length;
      $("#pSum").innerHTML = `<b style="color:${C.green7}">${ok} aberta(s)</b> · <b style="color:${C.red}">${r.results.length - ok} fechada(s)</b>`;
      const maxMs = Math.max(1, ...r.results.filter(x => x.ok).map(x => x.ms));
      $("#pRes").innerHTML = `<table class="tbl"><thead><tr><th>Host</th><th>Porta</th><th>Status</th><th>Latência</th><th>Detalhe</th></tr></thead><tbody>` +
        r.results.map(x => `<tr><td class="mono">${esc(x.host)}</td><td class="mono">${x.port}</td><td>${pill(x.ok ? "success" : "unreachable").replace(ST.success.t, "Aberta").replace(ST.unreachable.t, "Fechada")}</td>
          <td style="width:180px">${x.ok ? `<div class="row" style="gap:8px"><div class="lat" style="width:${Math.max(4, x.ms / maxMs * 110)}px"></div><span class="mono" style="font-size:12px">${x.ms} ms</span></div>` : "—"}</td>
          <td class="muted" style="font-size:13px">${esc(x.detail)}</td></tr>`).join("") +
        (r.invalid.length ? `<tr><td colspan="5"><span class="chip bad">Inválidos: ${esc(r.invalid.join(", "))}</span></td></tr>` : "") + "</tbody></table>";
      chLat.data.labels = r.results.map(x => x.host);
      chLat.data.datasets[0].data = r.results.map(x => x.ok ? x.ms : 0);
      chLat.data.datasets[0].backgroundColor = r.results.map(x => x.ok ? (x.ms > 150 ? C.amber : C.green) : C.red);
      chLat.update();
    } catch (err) { toast(err.message, true); $("#pRes").innerHTML = ""; }
    $("#pGo").disabled = false;
  };
  if (pre.text) $("#pGo").click();
}

boot();
})();
