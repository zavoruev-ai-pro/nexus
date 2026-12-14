#!/usr/bin/env python3
import base64
import json
from http.server import BaseHTTPRequestHandler, HTTPServer

CONFIG_PATH = "/opt/nexus-proxy/config.env"


def load_env():
    env = {}
    with open(CONFIG_PATH) as f:
        for line in f:
            if "=" in line:
                k, v = line.strip().split("=", 1)
                env[k] = v.strip('"')
    return env


def build_singbox_config(env):
    server_addr = (
        env["USER_DOMAIN"]
        if env.get("USE_HTTPS") == "true" and env.get("USER_DOMAIN")
        else env["SERVER_IP"]
    )
    direct_domains = [
        ".kz", ".ru", ".by", ".uz", ".local",
        "kaspi.kz", "egov.kz", "halykbank.kz", "altyn-i.kz", "bcc.kz", "jusan.kz",
        "sberbank.ru", "tbank.ru", "gosuslugi.ru", "yandex.ru", "ya.ru", "vk.com", "mail.ru"
    ]
    config = {
        "log": {"level": "warn", "timestamp": True},
        "dns": {
            "servers": [
                {"tag": "remote-dns", "address": "https://1.1.1.1/dns-query", "detour": "proxy"},
                {"tag": "local-dns", "address": "local", "detour": "direct"}
            ],
            "rules": [
                {"outbound": ["any"], "server": "local-dns"},
                {"domain_suffix": direct_domains, "server": "local-dns"}
            ],
            "final": "remote-dns",
            "strategy": "prefer_ipv4"
        },
        "inbounds": [
            {
                "type": "tun",
                "tag": "tun-in",
                "inet4_address": "172.19.0.1/30",
                "auto_route": True,
                "strict_route": True,
                "sniff": True
            }
        ],
        "outbounds": [
            {
                "type": "selector",
                "tag": "proxy",
                "outbounds": ["auto", "NEXUS-REALITY", "NEXUS-XHTTP", "direct"],
                "default": "auto"
            },
            {
                "type": "urltest",
                "tag": "auto",
                "outbounds": ["NEXUS-REALITY", "NEXUS-XHTTP"],
                "url": "https://www.gstatic.com/generate_204",
                "interval": "3m"
            },
            {
                "type": "vless",
                "tag": "NEXUS-REALITY",
                "server": server_addr,
                "server_port": 443,
                "uuid": env["USER_UUID"],
                "flow": "xtls-rprx-vision",
                "tls": {
                    "enabled": True,
                    "server_name": env["SNI"],
                    "utls": {"enabled": True, "fingerprint": "chrome"},
                    "reality": {
                        "enabled": True,
                        "public_key": env["PUB_KEY"],
                        "short_id": env["SHORT_ID"]
                    }
                }
            },
            {
                "type": "vless",
                "tag": "NEXUS-XHTTP",
                "server": server_addr,
                "server_port": 8443,
                "uuid": env["USER_UUID"],
                "transport": {
                    "type": "xhttp",
                    "path": env["XHTTP_PATH"],
                    "mode": "auto"
                },
                "tls": {
                    "enabled": True,
                    "server_name": env["SNI"],
                    "utls": {"enabled": True, "fingerprint": "chrome"},
                    "reality": {
                        "enabled": True,
                        "public_key": env["PUB_KEY"],
                        "short_id": env["SHORT_ID"]
                    }
                }
            },
            {"type": "direct", "tag": "direct"},
            {"type": "block", "tag": "block"},
            {"type": "dns", "tag": "dns-out"}
        ],
        "route": {
            "rules": [
                {"protocol": "dns", "outbound": "dns-out"},
                {"ip_is_private": True, "outbound": "direct"},
                {"domain_suffix": direct_domains, "outbound": "direct"}
            ],
            "final": "proxy",
            "auto_detect_interface": True
        }
    }
    return json.dumps(config, indent=2, ensure_ascii=False)


def build_clash_config(env):
    server_addr = (
        env["USER_DOMAIN"]
        if env.get("USE_HTTPS") == "true" and env.get("USER_DOMAIN")
        else env["SERVER_IP"]
    )
    return f"""port: 7890
socks-port: 7891
allow-lan: false
mode: rule
log-level: warning
dns:
  enable: true
  enhanced-mode: fake-ip
  nameserver:
    - 1.1.1.1
    - 8.8.8.8
  nameserver-policy:
    '+.kz': system
    '+.ru': system

proxies:
  - name: "NEXUS-REALITY"
    type: vless
    server: {server_addr}
    port: 443
    uuid: {env["USER_UUID"]}
    network: tcp
    tls: true
    udp: true
    flow: xtls-rprx-vision
    servername: {env["SNI"]}
    reality-opts:
      public-key: {env["PUB_KEY"]}
      short-id: {env["SHORT_ID"]}
    client-fingerprint: chrome

proxy-groups:
  - name: "NEXUS-PROXY"
    type: select
    proxies:
      - "NEXUS-REALITY"
      - DIRECT

rules:
  - DOMAIN-SUFFIX,kz,DIRECT
  - DOMAIN-SUFFIX,ru,DIRECT
  - DOMAIN-SUFFIX,by,DIRECT
  - DOMAIN-SUFFIX,uz,DIRECT
  - GEOIP,KZ,DIRECT,no-resolve
  - GEOIP,RU,DIRECT,no-resolve
  - GEOIP,PRIVATE,DIRECT,no-resolve
  - MATCH,NEXUS-PROXY
"""


def build_base64_links(env):
    server_addr = (
        env["USER_DOMAIN"]
        if env.get("USE_HTTPS") == "true" and env.get("USER_DOMAIN")
        else env["SERVER_IP"]
    )
    l1 = f"vless://{env['USER_UUID']}@{server_addr}:443?type=tcp&security=reality&pbk={env['PUB_KEY']}&fp=chrome&sni={env['SNI']}&sid={env['SHORT_ID']}&spx=%2F&flow=xtls-rprx-vision#NEXUS-REALITY"
    l2 = f"vless://{env['USER_UUID']}@{server_addr}:8443?type=xhttp&path={env['XHTTP_PATH']}&mode=auto&security=reality&pbk={env['PUB_KEY']}&fp=chrome&sni={env['SNI']}&sid={env['SHORT_ID']}&spx=%2F#NEXUS-XHTTP"
    raw = f"{l1}\n{l2}".encode("utf-8")
    return base64.b64encode(raw).decode("utf-8")


class SubHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        env = load_env()
        expected_path = f"/sub/{env['SUB_TOKEN']}"
        if self.path != expected_path:
            self.send_response(404)
            self.end_headers()
            self.wfile.write(b"Not Found")
            return

        ua = self.headers.get("User-Agent", "").lower()
        self.send_response(200)
        self.send_header("Profile-Title", "NEXUS PROXY")
        self.send_header("Profile-Update-Interval", "12")

        # Sing-box клиенты (Hiddify, Karing, NekoBox)
        if any(k in ua for k in ["hiddify", "sing-box", "karing", "nekobox", "nekoray"]):
            body = build_singbox_config(env).encode("utf-8")
            self.send_header("Content-Type", "application/json; charset=utf-8")
        # Clash / Mihomo клиенты (роутеры, FlClash, Stash)
        elif any(k in ua for k in ["clash", "flclash", "mihomo", "stash"]):
            body = build_clash_config(env).encode("utf-8")
            self.send_header("Content-Type", "text/yaml; charset=utf-8")
        # Xray клиенты (Happ, v2rayNG, v2rayN, Streisand, Shadowrocket)
        else:
            body = build_base64_links(env).encode("utf-8")
            self.send_header("Content-Type", "text/plain; charset=utf-8")

        self.end_headers()
        self.wfile.write(body)

    def log_message(self, format, *args):
        return


if __name__ == "__main__":
    env = load_env()
    bind_host = "127.0.0.1" if env.get("USE_HTTPS") == "true" else "0.0.0.0"
    port = int(env.get("INTERNAL_SUB_PORT", 2098))
    server = HTTPServer((bind_host, port), SubHandler)
    server.serve_forever()