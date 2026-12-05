# -*- coding: utf-8 -*-
"""
mihomo-gate 本地控制服务

只用 Python 标准库，不需要 pip install。

接口
    GET  /                控制面板（web/dist 或 lite），末尾注入一键启停 + 进程分流两个脚本
    GET  /toggle.js       一键启停按钮脚本
    GET  /procs.js        进程分流面板脚本
    GET  /api/groups      精简后的节点状态
    GET  /api/procs       进程白名单 + 当前运行中的进程
    POST /api/select      切换节点
    POST /api/start       启动内核
    POST /api/stop        停止内核
    POST /api/toggle      一键切换：在跑就停，停着就起
    POST /api/procs/add?name=xxx     加入进程白名单（改配置 + 热重载）
    POST /api/procs/remove?name=xxx  移出

只监听 127.0.0.1，不对外暴露。
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
# 前端择优：有 web/dist（zashboard 等完整面板）就用它，否则回退到内置的 lite 极简页
_WEBDIST = os.path.join(HERE, "web", "dist")
ROOT = _WEBDIST if os.path.isdir(_WEBDIST) else os.path.join(HERE, "lite")
SCRIPTS = ("toggle.js", "procs.js")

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

# ---------------- 进程分流 ----------------
CONFIG_PATH = os.path.join(HERE, "config.yaml")
PROC_BEGIN = "# ==== PROCESS-WHITELIST:BEGIN ===="
PROC_END = "# ==== PROCESS-WHITELIST:END ===="
PROC_GROUP = "🚀节点选择"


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


def core_alive():
    try:
        api_call("/version", timeout=2)
        return True
    except Exception:
        return False


# ---------------- 进程白名单读写 ----------------

def read_procs():
    """从 config.yaml 的标记区块里读出已选进程"""
    try:
        with open(CONFIG_PATH, "r", encoding="utf-8") as f:
            txt = f.read()
    except Exception:
        return []
    m = re.search(re.escape(PROC_BEGIN) + r"(.*?)" + re.escape(PROC_END), txt, re.S)
    if not m:
        return []
    out = []
    for line in m.group(1).splitlines():
        mm = re.match(r"\s*-\s*PROCESS-NAME,([^,]+),", line)
        if mm:
            out.append(mm.group(1).strip())
    return out


def write_procs(names):
    """把白名单写回 config.yaml 的标记区块，返回是否成功"""
    try:
        with open(CONFIG_PATH, "r", encoding="utf-8") as f:
            txt = f.read()
    except Exception:
        return False
    if PROC_BEGIN not in txt or PROC_END not in txt:
        return False

    lines = [PROC_BEGIN]
    if names:
        for n in names:
            lines.append("  - PROCESS-NAME,%s,%s" % (n, PROC_GROUP))
    else:
        lines.append("  # （空）")
    lines.append("  " + PROC_END)
    block = "\n".join(lines)

    new = re.sub(re.escape(PROC_BEGIN) + r".*?" + re.escape(PROC_END), lambda _: block, txt, flags=re.S)
    if new == txt and names:
        return True
    try:
        with open(CONFIG_PATH, "w", encoding="utf-8") as f:
            f.write(new)
        return True
    except Exception:
        return False


def reload_core():
    """热重载配置。mihomo 只接受绝对路径（相对路径会返回 Body invalid）"""
    try:
        api_call("/configs", "PUT", {"path": os.path.abspath(CONFIG_PATH)}, timeout=30)
        return True
    except Exception:
        return False


def list_running():
    """当前运行中的进程名（去重、按名字排序）"""
    try:
        out = subprocess.run(
            ["tasklist", "/FO", "CSV", "/NH"],
            capture_output=True, text=True, timeout=25,
            encoding="utf-8", errors="ignore",
        ).stdout
    except Exception:
        return []
    names = set()
    for line in out.splitlines():
        line = line.strip()
        if not line.startswith('"'):
            continue
        parts = line.split("\",\"")
        if len(parts) < 2:
            continue
        n = parts[0].strip('"').strip()
        if n.lower().endswith(".exe"):
            names.add(n)
    return sorted(names, key=str.lower)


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
        items.sort(key=lambda x: (x["d"] <= 0, x["d"]))
        out["groups"][g] = {"now": d.get("now", ""), "nodes": items}

    try:
        c = api_call("/connections", timeout=3)
        out["up"] = c.get("uploadTotal", 0)
        out["down"] = c.get("downloadTotal", 0)
    except Exception:
        pass
    return out


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    # ---------- 静态 ----------
    def translate_path(self, path):
        p = super().translate_path(path)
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
        """读首页：去掉 service worker 注册（它会缓存旧页面），
        再把我们的脚本插进去。这样不用改第三方面板的构建产物。"""
        idx = os.path.join(ROOT, "index.html")
        try:
            with open(idx, "r", encoding="utf-8") as f:
                html = f.read()
        except Exception:
            return self.send_error(404, "index.html not found")

        # 去掉 PWA 的 service worker 注册：它会缓存旧页面，导致改了看不到
        html = re.sub(r"<script[^>]*registerSW\.js[^>]*></script>", "", html)

        return self._send_bytes(html.encode("utf-8"), "text/html; charset=utf-8")

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path

        if path.lstrip("/") in SCRIPTS:
            name = path.lstrip("/")
            try:
                with open(os.path.join(HERE, name), "rb") as f:
                    data = f.read()
                try:
                    import time as _t
                    with open(os.path.join(HERE, "panel_access.log"), "a", encoding="utf-8") as lf:
                        lf.write("%s %s %d\n" % (_t.strftime("%H:%M:%S"), name, len(data)))
                except Exception:
                    pass
                return self._send_bytes(data, "application/javascript; charset=utf-8")
            except Exception:
                return self.send_error(404, name + " not found")

        if path.startswith("/api/groups"):
            try:
                return self._send(collect())
            except Exception as e:
                return self._send({"running": False, "err": str(e)}, 500)

        if path.startswith("/api/procs"):
            try:
                return self._send({
                    "selected": read_procs(),
                    "running": list_running(),
                    "group": PROC_GROUP,
                })
            except Exception as e:
                return self._send({"err": str(e)}, 500)

        if path in ("/procs", "/procs/"):
            try:
                with open(os.path.join(HERE, "procs.html"), "rb") as f:
                    return self._send_bytes(f.read(), "text/html; charset=utf-8")
            except Exception:
                return self.send_error(404, "procs.html not found")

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

            if u.path in ("/api/procs/add", "/api/procs/remove"):
                name = (q.get("name", [""])[0] or "").strip()
                # 只接受形如 xxx.exe 的进程名，挡掉逗号/换行等能破坏 YAML 的字符
                if (not name.lower().endswith(".exe")
                        or any(c in name for c in ',\r\n"\'')
                        or len(name) > 120):
                    return self._send({"ok": False, "err": "进程名不合法"}, 400)

                cur = read_procs()
                low = [c.lower() for c in cur]
                if u.path.endswith("/add"):
                    if name.lower() not in low:
                        cur.append(name)
                else:
                    cur = [c for c in cur if c.lower() != name.lower()]

                if not write_procs(cur):
                    return self._send({"ok": False, "err": "config.yaml 里找不到标记区块"}, 500)
                reloaded = reload_core()
                return self._send({"ok": True, "selected": cur, "reloaded": reloaded})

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



