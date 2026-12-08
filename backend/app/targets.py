"""Expansão de alvos: hostnames, IPs, host:porta, CIDR e faixas."""
import ipaddress
import re

_RANGE_FULL = re.compile(r"^(\d{1,3}(?:\.\d{1,3}){3})\s*-\s*(\d{1,3}(?:\.\d{1,3}){3})$")
_RANGE_SHORT = re.compile(r"^(\d{1,3}\.\d{1,3}\.\d{1,3}\.)(\d{1,3})\s*-\s*(\d{1,3})$")
_HOST = re.compile(r"^[A-Za-z0-9_.\-]+(?::\d{1,5})?$")


def expand_targets(text: str, limit: int) -> tuple[list[str], list[str]]:
    """Retorna (alvos válidos, entradas inválidas)."""
    out: list[str] = []
    invalid: list[str] = []
    seen: set[str] = set()

    def add(h: str):
        if h not in seen:
            seen.add(h)
            out.append(h)

    tokens = [t.strip() for t in re.split(r"[\n,;]+", text or "") if t.strip()]
    for tok in tokens:
        if tok.startswith("#"):
            continue
        try:
            if "/" in tok:
                net = ipaddress.ip_network(tok, strict=False)
                hosts = list(net.hosts()) if net.num_addresses > 2 else list(net)
                if len(out) + len(hosts) > limit:
                    raise ValueError("limite")
                for ip in hosts:
                    add(str(ip))
                continue
            m = _RANGE_FULL.match(tok)
            if m:
                a, b = ipaddress.ip_address(m.group(1)), ipaddress.ip_address(m.group(2))
                if int(b) < int(a) or int(b) - int(a) + len(out) >= limit:
                    raise ValueError("faixa")
                for i in range(int(a), int(b) + 1):
                    add(str(ipaddress.ip_address(i)))
                continue
            m = _RANGE_SHORT.match(tok)
            if m:
                pre, s, e = m.group(1), int(m.group(2)), int(m.group(3))
                if not (0 <= s <= e <= 255) or e - s + len(out) >= limit:
                    raise ValueError("faixa")
                for i in range(s, e + 1):
                    add(f"{pre}{i}")
                continue
            if _HOST.match(tok):
                add(tok.lower())
                continue
            raise ValueError("formato")
        except ValueError:
            invalid.append(tok)
        if len(out) >= limit:
            break
    return out[:limit], invalid


def split_host_port(target: str, default_port: int) -> tuple[str, int]:
    if target.count(":") == 1:
        h, p = target.split(":")
        return h, int(p)
    return target, default_port
