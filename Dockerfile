# =============================================================================
#  Venosan Remote Runner — imagem única (API + interface + pwsh + analisadores)
# =============================================================================
ARG BASE_IMAGE=python:3.12-slim-bookworm
FROM ${BASE_IMAGE}

ARG PWSH_VERSION=7.4.6
ARG PSSA_VERSION=1.23.0
ARG WITH_KERBEROS=false

ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 \
    HOME=/home/runner \
    POWERSHELL_TELEMETRY_OPTOUT=1 POWERSHELL_UPDATECHECK=Off DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    RUNNER_DATA_DIR=/data RUNNER_FRONTEND_DIR=/app/frontend RUNNER_TEMPLATES_DIR=/app/templates

# PowerShell 7 (execução local + parser da sandbox) e PSScriptAnalyzer (lint)
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl unzip libicu72 tini \
 && if [ "$WITH_KERBEROS" = "true" ]; then apt-get install -y --no-install-recommends gcc libkrb5-dev krb5-user; fi \
 && ARCH=$(dpkg --print-architecture | sed 's/amd64/x64/') \
 && curl -fsSL -o /tmp/pwsh.tgz "https://github.com/PowerShell/PowerShell/releases/download/v${PWSH_VERSION}/powershell-${PWSH_VERSION}-linux-${ARCH}.tar.gz" \
 && mkdir -p /opt/microsoft/powershell && tar xzf /tmp/pwsh.tgz -C /opt/microsoft/powershell \
 && chmod +x /opt/microsoft/powershell/pwsh && ln -s /opt/microsoft/powershell/pwsh /usr/bin/pwsh \
 && MOD=/usr/local/share/powershell/Modules/PSScriptAnalyzer/${PSSA_VERSION} && mkdir -p "$MOD" \
 && curl -fsSL -o /tmp/pssa.zip "https://github.com/PowerShell/PSScriptAnalyzer/releases/download/${PSSA_VERSION}/PSScriptAnalyzer.${PSSA_VERSION}.nupkg" \
 && unzip -q /tmp/pssa.zip -d "$MOD" \
 && rm -rf /tmp/pwsh.tgz /tmp/pssa.zip /var/lib/apt/lists/* \
 && apt-get purge -y unzip && apt-get autoremove -y

WORKDIR /app
COPY backend/requirements.txt ./backend/
RUN pip install --no-cache-dir -r backend/requirements.txt \
 && if [ "$WITH_KERBEROS" = "true" ]; then pip install --no-cache-dir "pywinrm[kerberos]"; fi

COPY backend  ./backend
COPY frontend ./frontend
COPY templates ./templates

RUN useradd -r -u 10001 -d /home/runner -m runner && mkdir -p /data && chown runner:runner /data
USER runner
VOLUME ["/data"]
EXPOSE 8080
WORKDIR /app/backend
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s CMD curl -fs http://127.0.0.1:8080/api/health || exit 1
ENTRYPOINT ["tini", "--"]
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8080", "--proxy-headers", "--forwarded-allow-ips", "*"]
