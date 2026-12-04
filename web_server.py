# -*- coding: utf-8 -*-
"""
mihomo-gate 本地控制服务

只用 Python 标准库，不需要 pip install。

接口
    GET  /            控制面板（web/dist 或 lite），并在末尾注入一键启停按钮
    GET  /toggle.js   一键启停按钮脚本
    GET  /api/groups  精简后的节点状态（把 mihomo 约 500KB 的响应裁到几 KB）
    POST /api/select  切换节点
    POST /api/start   启动内核
    POST /api/stop    停止内核
    POST /api/toggle  一键切换：在跑就停，停着就起

只监听 127.0.0.1，不对外暴露。
"""
import json
import os
import re
import subprocess
import sys
import urllib.parse
import urllib.request
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
# 前端择优：有 web/dist（zashboard 等完整面板）就用它，否则回退到内置的 lite 极简页
_WEBDIST = os.path.join(HERE, "web", "dist")
ROOT = _WEBDIST if os.path.isdir(_WEBDIST) else os.path.join(HERE, "lite")
TOGGLE_JS = os.path.join(HERE, "toggle.js")

PORT = 8081
API = "http://127.0.0.1:9090"
TASK = "MihomoTun"

# 面板要关心的代理组；想加就在 config.yaml 里加组，再把组名写到这里
GROUPS = ["🚀节点选择"]
AUTO = "♻️自动选择"

# 订阅里常混进来的非节点条目，直接过滤
SKIP = ("剩余流量", "套餐到期", "到期时间")

# config.yaml 里 proxy-providers 用的名字
PROVIDER = "sub"


def api_call(path, method="GET", payload=None, timeout=4):
    data = None
    headers = {}
    if payload is not None:
        data = json.dumps(payload).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(API + path, data=data, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        body = r.read()
    return json.loads(body) if body else {}


def collect():
    try:
        raw = api_call("/proxies")
    except Exception:
        return {"running": False}
    px = raw.get("proxies") or {}

    # 用了 proxy-providers 之后，节点详情不在 /proxies 顶层，
    # 延迟数据要从 provider 里取（这是个很容易踩的坑）
    delays = {}
    try:
        prov = api_call("/providers/proxies/" + PROVIDER)
        for p in prov.get("proxies") or []:
            hist = p.get("history") or []
            try:
                delays[p.get("name")] = int(hist[-1].get("delay", -1)) if hist else -1
            except Exception:
                delays[p.get("name")] = -1
    except Exception:
        pass

    out = {"running": True, "groups": {}, "up": 0, "down": 0}
    for g in GROUPS:
        d = px.get(g)
        if not d:
            continue
        items = []
        for n in d.get("all", []):
            if any(s in n for s in SKIP) or n == AUTO or n == g:
                continue
            items.append({"n": n, "d": delays.get(n, -1)})
        # 有延迟的排前面、按快慢排；不通的沉底
        items.sort(key=lambda x: (x["d"] <= 0, x["d"]))
        out["groups"][g] = {"now": d.get("now", ""), "nodes": items}

    try:
        c = api_call("/connections", timeout=3)
        out["up"] = c.get("uploadTotal", 0)
        out["down"] = c.get("downloadTotal", 0)
    except Exception:
        pass
    return out


def core_alive():
    try:
        api_call("/version", timeout=2)
        return True
    except Exception:
        return False


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    # ---------- 静态 ----------
    def translate_path(self, path):
        p = super().translate_path(path)
        # 单页应用回退
        if not os.path.exists(p) and not os.path.splitext(p)[1]:
            return os.path.join(ROOT, "index.html")
        return p

    def _send(self, obj, code=200):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _send_bytes(self, data, ctype):
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def _serve_index(self):
        """读首页，去掉 service worker 注册，再把一键启停按钮插进去。
        这样不用去改第三方面板的构建产物，换任何前端都能用。"""
        idx = os.path.join(ROOT, "index.html")
        try:
            with open(idx, "r", encoding="utf-8") as f:
                html = f.read()
        except Exception:
            return self.send_error(404, "index.html not found")

        # 去掉 PWA 的 service worker 注册：它会缓存旧页面，让注入看不到
        html = re.sub(r"<script[^>]*registerSW\.js[^>]*></script>", "", html)
        # 注入按钮
        if "toggle.js" not in html and "</body>" in html:
            html = html.replace("</body>", '  <script src="/toggle.js"></script>\n</body>')

        return self._send_bytes(html.encode("utf-8"), "text/html; charset=utf-8")

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path

        if path == "/toggle.js":
            try:
                with open(TOGGLE_JS, "rb") as f:
                    return self._send_bytes(f.read(), "application/javascript; charset=utf-8")
            except Exception:
                return self.send_error(404, "toggle.js not found")

        if path.startswith("/api/groups"):
            try:
                return self._send(collect())
            except Exception as e:
                return self._send({"running": False, "err": str(e)}, 500)

        if path in ("/", "/index.html"):
            return self._serve_index()

        return super().do_GET()

    def do_POST(self):
        u = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(u.query)
        try:
            if u.path == "/api/select":
                g = q.get("group", [""])[0]
                n = q.get("name", [""])[0]
                if not g or not n:
                    return self._send({"ok": False, "err": "缺少参数"}, 400)
                api_call("/proxies/" + urllib.parse.quote(g, safe=""), "PUT", {"name": n})
                return self._send({"ok": True})

            if u.path == "/api/start":
                subprocess.run(["schtasks", "/run", "/tn", TASK],
                               capture_output=True, shell=True)
                return self._send({"ok": True})

            if u.path == "/api/stop":
                subprocess.run(["schtasks", "/end", "/tn", TASK],
                               capture_output=True, shell=True)
                subprocess.run(["taskkill", "/F", "/IM", "mihomo.exe"],
                               capture_output=True, shell=True)
                return self._send({"ok": True})

            # 一键切换：在跑就停，停着就起
            if u.path == "/api/toggle":
                if core_alive():
                    subprocess.run(["schtasks", "/end", "/tn", TASK],
                                   capture_output=True, shell=True)
                    subprocess.run(["taskkill", "/F", "/IM", "mihomo.exe"],
                                   capture_output=True, shell=True)
                    return self._send({"ok": True, "running": False})
                subprocess.run(["schtasks", "/run", "/tn", TASK],
                               capture_output=True, shell=True)
                return self._send({"ok": True, "running": True})

            return self._send({"ok": False, "err": "未知接口"}, 404)
        except Exception as e:
            return self._send({"ok": False, "err": str(e)}, 500)

    def log_message(self, fmt, *args):
        pass


def main():
    if not os.path.isdir(ROOT):
        print("缺少前端目录:", ROOT)
        sys.exit(1)
    ThreadingHTTPServer.allow_reuse_address = True
    httpd = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    print("控制面板: http://127.0.0.1:%d" % PORT)
    httpd.serve_forever()


if __name__ == "__main__":
    main()
