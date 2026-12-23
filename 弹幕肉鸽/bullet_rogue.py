#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""星隙 · 弹幕肉鸽 v2。

启动入口与桌面控制台。卡牌位于 game_content.py，网页位于 templates/ 与 static/。
运行 python bullet_rogue.py 打开控制台；--cli 启动无窗口服务。
"""
import json, os, re, ssl, time, threading, datetime, webbrowser, ipaddress, queue, socket, sys, shutil, subprocess
import math, secrets, tempfile
try:
    import tkinter as tk
    from tkinter import ttk, messagebox, scrolledtext
    HAS_TK = True
except ImportError:
    HAS_TK = False
try:
    import urllib3; urllib3.disable_warnings(urllib3.exceptions.InsecureRequestWarning)
except Exception:
    pass
try:
    from cryptography import x509
    from cryptography.x509.oid import NameOID
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.backends import default_backend
    from cryptography.hazmat.primitives.asymmetric import rsa
    HAS_CRYPTO = True
except ImportError:
    HAS_CRYPTO = False
try:
    from flask import Flask, request, jsonify, Response
    import requests
    from werkzeug.serving import make_server
except ImportError:
    raise SystemExit("pip install flask requests")

BASE = os.path.dirname(os.path.abspath(__file__))
CFG_F = os.path.join(BASE, "bullet_rogue.json")
CERT_F = os.path.join(BASE, "br_cert.pem")
KEY_F = os.path.join(BASE, "br_key.pem")
LB_F = os.path.join(BASE, "leaderboard.json")
class RecentLogs(queue.Queue):
    """日志拥塞时丢弃旧消息，避免网络线程阻塞与长期内存增长。"""
    def put(self, item, block=True, timeout=None):
        try:
            super().put(item, block=False)
        except queue.Full:
            try:
                self.get_nowait()
            except queue.Empty:
                pass
            try:
                super().put(item, block=False)
            except queue.Full:
                pass

log_q = RecentLogs(maxsize=1500)

# 沿用 6.py 的命名：sakura_public_url 即内网穿透（SakuraFRP 等）给的公网地址，形如 frp-put.com:36166
DEFAULT_CFG = {
    # 默认只监听本机，公网地址由用户配置。
    "host": "127.0.0.1", "port": "8321", "https": False,
    "sakura_public_url": "", "cards_dir": "cards", "auto_open": True,
    "difficulty": "normal", "max_leaderboard": 20,
    # 音乐：控制台导入到 music_dir，客户端进服即自动播放
    "music_dir": "music", "music_enabled": True, "music_volume": 0.45, "music_shuffle": True,
    # 画面：发光特效等级（0=关闭，最干净最流畅 / 1=柔和 / 2=华丽）、背景模式
    "fx_level": 1, "bg_stars": True,
    # 背景：star=深空星域（默认，实时星流 + 动态云带 + 无限粒子循环） / pixel=像素点阵 / image=自定义图 / off=纯黑
    "bg_mode": "star", "bg_dir": "bg", "bg_file": "",
    "bg_speed": 45, "bg_alpha": 0.88, "bg_fit": "tile",
    # 记忆性：开关状态 / 窗口几何 / 上次穿透地址 / 是否开机自启服务
    "autostart": False, "geometry": "", "last_public": "", "memo": "",
}
DIFF_NAME = {"easy": "轻松", "normal": "普通", "hell": "炼狱"}
BG_NAME = {"pixel": "像素点阵", "star": "深空星域", "image": "自定义图片", "off": "纯黑"}

# ---------------------------------------------------------------- 卡牌池
# id 决定效果；带 stat/value 的卡牌走「通用数值通道」，前端无需改代码即可扩展。
from game_content import DEFAULT_CARDS, GAME_RULES
RARITY_ORDER = ["common", "rare", "epic", "legendary"]
RARITY_NAME = {"common": "普通", "rare": "稀有", "epic": "史诗", "legendary": "传说"}

REQUIRED = ("id", "name", "rarity", "desc")


def norm_card(d):
    if not isinstance(d, dict):
        raise ValueError("卡牌必须是字典")
    cid = str(d.get("id") or "").strip()
    if not re.fullmatch(r"[a-z][a-z0-9_]{0,47}", cid) or cid in {"constructor", "prototype", "__proto__"}:
        raise ValueError("id 必须为小写字母开头的字母、数字或下划线，最多 48 字符")
    rar = str(d.get("rarity") or "common").strip().lower()
    if rar not in RARITY_ORDER:
        rar = "common"
    try:
        mx = int(d.get("max") or 1)
    except Exception:
        mx = 1
    c = {"id": cid, "name": str(d.get("name") or cid).strip(), "icon": str(d.get("icon") or "◆").strip(),
         "rarity": rar, "max": min(999, max(1, mx)), "desc": str(d.get("desc") or "").strip()[:500],
         "tags": [str(t)[:24] for t in (d.get("tags") or [])[:8]]}
    if d.get("stat"):
        c["stat"] = str(d["stat"])
        try:
            c["value"] = float(d.get("value") or 0)
        except Exception:
            raise ValueError("value 必须是有限数值")
        if c["stat"] not in {"damage", "rate", "speed", "pierce", "shots", "fan"}:
            raise ValueError("不支持的 stat")
        if not math.isfinite(c["value"]) or not 0 < c["value"] <= 10:
            raise ValueError("value 必须大于 0 且不超过 10")
    elif cid not in {c["id"] for c in DEFAULT_CARDS}:
        raise ValueError("自定义卡必须提供 stat 和 value")
    return c


def load_cards(get_dir):
    """内置卡池 + cards/ 目录 .json 热扩展（同名 id 覆盖），风格同 6.py 的 load_contents。"""
    pool = {}
    for d in DEFAULT_CARDS:
        try:
            c = norm_card(d); pool[c["id"]] = c
        except Exception as e:
            log_q.put({"time": now(), "category": "系统", "ip": "-", "device": "-", "ua": "-",
                       "path": "内置卡牌", "status": "-", "note": f"跳过：{e}"})
    dirpath = get_dir()
    if not os.path.isabs(dirpath):
        dirpath = os.path.join(BASE, dirpath)
    if os.path.isdir(dirpath):
        for fn in sorted(os.listdir(dirpath)):
            if os.path.splitext(fn)[1].lower() != ".json":
                continue
            p = os.path.join(dirpath, fn)
            try:
                with open(p, encoding="utf-8") as stream:
                    j = json.load(stream)
                for d in (j if isinstance(j, list) else [j]):
                    c = norm_card(d); pool[c["id"]] = c
            except Exception as e:
                log_q.put({"time": now(), "category": "系统", "ip": "-", "device": "-", "ua": "-",
                           "path": f"卡牌 {fn}", "status": "-", "note": f"加载失败：{e}"})
    return [pool[k] for k in sorted(pool, key=lambda k: (RARITY_ORDER.index(pool[k]["rarity"]), k))]


CARD_TEMPLATE = {
    "id": "my_card", "name": "自定义卡", "icon": "◆", "rarity": "rare", "max": 3,
    "desc": "写清楚效果；若只是加数值，用 stat/value 走通用通道",
    "tags": ["自定义"], "stat": "damage", "value": 0.1,
}

# ---------------------------------------------------------------- 基础工具
def now():
    return datetime.datetime.now().strftime("%H:%M:%S")


def load_cfg():
    """读配置（记忆性核心）：老版本 public_url 自动迁移到 sakura_public_url；bg_stars 迁移到 bg_mode。"""
    c = dict(DEFAULT_CFG)
    raw = {}
    if os.path.exists(CFG_F):
        try:
            with open(CFG_F, encoding="utf-8") as stream:
                raw = json.load(stream) or {}
            if not isinstance(raw, dict):
                raw = {}
            c.update(raw)
        except Exception:
            pass
    if not c.get("sakura_public_url") and c.get("public_url"):
        c["sakura_public_url"] = c["public_url"]
    # 老配置只存了 bg_stars=True/False：关→纯黑，开→像素点阵
    if "bg_mode" not in raw:
        c["bg_mode"] = "off" if raw.get("bg_stars") is False else "star"
    # 兼容历史命名（pixels / photo / stars）
    _ALIAS = {"pixels": "pixel", "photo": "star", "stars": "star", "starsphoto": "star",
              "image": "image", "picture": "image", "off": "off", "none": "off"}
    c["bg_mode"] = _ALIAS.get(str(c.get("bg_mode") or "").strip().lower(),
                              str(c.get("bg_mode") or "").strip().lower())
    if str(c.get("bg_mode") or "") not in BG_NAME:
        c["bg_mode"] = "pixel"
    for k in ("host", "port", "cards_dir", "sakura_public_url", "last_public", "memo", "geometry",
              "bg_mode", "bg_dir", "bg_file", "bg_fit"):
        c[k] = str(c.get(k) or DEFAULT_CFG.get(k, ""))
    c["difficulty"] = c["difficulty"] if c.get("difficulty") in DIFF_NAME else "normal"
    c["fx_level"] = int(max(0, min(2, _fnum(c.get("fx_level"), 1))))
    c["music_volume"] = max(0, min(1, _fnum(c.get("music_volume"), .45)))
    c["bg_alpha"] = max(0, min(1, _fnum(c.get("bg_alpha"), .88)))
    c["bg_speed"] = max(0, min(200, _fnum(c.get("bg_speed"), 45)))
    return c


def save_cfg(c):
    tmp = dict(c)
    tmp["last_public"] = str(c.get("sakura_public_url") or "")
    atomic_json(CFG_F, tmp)


def atomic_json(filename, value):
    fd, temp = tempfile.mkstemp(prefix=".br-", suffix=".tmp", dir=os.path.dirname(filename))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(value, stream, ensure_ascii=False, indent=2, allow_nan=False)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temp, filename)
    finally:
        if os.path.exists(temp):
            os.remove(temp)


MUSIC_EXT = (".mp3", ".wav", ".ogg", ".m4a", ".flac", ".aac", ".opus")


def music_dir(raw):
    try:
        d = str(raw or "music").strip() or "music"
    except Exception:
        d = "music"
    if not os.path.isabs(d):
        d = os.path.join(BASE, d)
    return d


def list_music(raw):
    d = music_dir(raw)
    if not os.path.isdir(d):
        return []
    out = []
    for fn in sorted(os.listdir(d)):
        if os.path.splitext(fn)[1].lower() not in MUSIC_EXT:
            continue
        try:
            sz = os.path.getsize(os.path.join(d, fn))
        except Exception:
            sz = 0
        out.append({"name": fn, "size": sz, "url": "/api/music/" + requests.utils.quote(fn)})
    return out


BG_EXT = (".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp")


def bg_dir(raw):
    try:
        d = str(raw or "bg").strip() or "bg"
    except Exception:
        d = "bg"
    if not os.path.isabs(d):
        d = os.path.join(BASE, d)
    return d


def list_bg(raw):
    d = bg_dir(raw)
    if not os.path.isdir(d):
        return []
    out = []
    for fn in sorted(os.listdir(d)):
        if os.path.splitext(fn)[1].lower() not in BG_EXT:
            continue
        try:
            sz = os.path.getsize(os.path.join(d, fn))
        except Exception:
            sz = 0
        out.append({"name": fn, "size": sz, "url": "/api/bg/" + requests.utils.quote(fn)})
    return out


def pub_url(raw):
    raw = (raw or "").strip()
    if not raw:
        return ""
    return raw.rstrip("/") if re.match(r"^https?://", raw) else "https://" + raw.split("/")[0]


def host_of(raw):
    h = pub_url(raw).replace("https://", "")
    return h.split(":")[0] if ":" in h else h


def lan_ip():
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80)); ip = s.getsockname()[0]; s.close()
        return ip
    except Exception:
        try:
            return socket.gethostbyname(socket.gethostname())
        except Exception:
            return "127.0.0.1"


def ensure_cert(pubhost=None):
    if not HAS_CRYPTO:
        return None, None
    if os.path.exists(CERT_F) and os.path.exists(KEY_F):
        return CERT_F, KEY_F
    try:
        key = rsa.generate_private_key(public_exponent=65537, key_size=2048, backend=default_backend())
        name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "localhost")])
        san = [x509.DNSName("localhost"), x509.IPAddress(ipaddress.ip_address("127.0.0.1"))]
        if pubhost:
            try:
                san.append(x509.IPAddress(ipaddress.ip_address(pubhost)))
            except ValueError:
                san.append(x509.DNSName(pubhost))
        n = datetime.datetime.utcnow()
        cert = (x509.CertificateBuilder().subject_name(name).issuer_name(name).public_key(key.public_key())
                .serial_number(x509.random_serial_number()).not_valid_before(n)
                .not_valid_after(n + datetime.timedelta(days=3650))
                .add_extension(x509.SubjectAlternativeName(san), critical=False)
                .sign(key, hashes.SHA256(), default_backend()))
        open(KEY_F, "wb").write(key.private_bytes(serialization.Encoding.PEM,
                                                  serialization.PrivateFormat.TraditionalOpenSSL,
                                                  serialization.NoEncryption()))
        open(CERT_F, "wb").write(cert.public_bytes(serialization.Encoding.PEM))
        return CERT_F, KEY_F
    except Exception as e:
        print("cert fail", e)
        return None, None


def parse_device(ua):
    ua = ua or ""
    if not ua:
        return "未知设备"
    for k, v in [("iPhone", "iPhone"), ("Android", "Android手机"), ("iPad", "iPad"),
                 ("Windows", "Windows电脑"), ("Macintosh", "Mac电脑"), ("Linux", "Linux设备")]:
        if k in ua:
            return v
    if "bot" in ua.lower() or "spider" in ua.lower():
        return "爬虫/机器人"
    return "其他设备"


BAD_PATH = [".env", "wp-", "admin", "php", "shell", "curl", "backup", ".git", "xmlrpc"]
lb_lock = threading.Lock()


def load_lb():
    if not os.path.exists(LB_F):
        return []
    try:
        with open(LB_F, encoding="utf-8") as stream:
            j = json.load(stream)
        return [r for r in j if isinstance(r, dict) and type(r.get("score")) is int and r["score"] >= 0] if isinstance(j, list) else []
    except Exception:
        return []


def save_lb(arr):
    atomic_json(LB_F, arr)


# ---------------------------------------------------------------- Flask
def _fnum(v, default=0.0):
    try:
        value = float(v)
        return value if math.isfinite(value) else default
    except Exception:
        return default


def create_app(get_cfg, get_cards):
    app = Flask(__name__, static_folder=os.path.join(BASE, "static"))
    app.config["MAX_CONTENT_LENGTH"] = 16 * 1024
    hits = {}
    lock = threading.Lock()
    runs = {}
    app.extensions["br_runs"] = runs

    @app.before_request
    def validate_api_request():
        if request.method == "POST" and request.path.startswith("/api/"):
            if not isinstance(request.get_json(silent=True), dict):
                return jsonify(ok=False, error="请求必须为 JSON 对象"), 400
            # 只使用实际连接地址；未经配置的客户端转发头不参与信任判断。
            key = request.remote_addr or "?"
            t = time.monotonic()
            with lock:
                for ip in list(hits):
                    hits[ip] = [v for v in hits[ip] if t - v < 60]
                    if not hits[ip]:
                        del hits[ip]
                arr = hits.setdefault(key, [])
                if len(arr) >= 180:
                    return jsonify(ok=False, error="提交过于频繁，请稍后重试"), 429
                arr.append(t)

    @app.errorhandler(413)
    def request_too_large(error):
        return jsonify(ok=False, error="请求内容过大"), 413

    @app.after_request
    def audit(resp):
        ip = request.remote_addr or "?"
        ua = request.user_agent.string or ""
        path = request.path
        cat, note = "访问", ""
        if path.startswith("/api/"):
            cat = "API"
        if any(b in path.lower() for b in BAD_PATH):
            cat, note = "安全", "可疑路径扫描"
        elif not ua:
            cat, note = "安全", "空User-Agent"
        resp.headers["X-Content-Type-Options"] = "nosniff"
        log_q.put({"time": now(), "category": cat, "ip": ip, "device": parse_device(ua), "ua": ua,
                   "path": f"{request.method} {path}", "status": resp.status_code, "note": note})
        return resp

    @app.route("/")
    def index():
        # 把内置卡池注入页面作为兜底：即使 /api/cards 出问题也能正常抽卡
        try:
            html = GAME_HTML.replace(
                "/*__FALLBACK__*/",
                "const FALLBACK_CARDS=" + json.dumps(get_cards(), ensure_ascii=False).replace("<", "\\u003c")
                + ";const GAME_RULES=" + json.dumps(GAME_RULES) + ";", 1)
        except Exception:
            html = GAME_HTML
        return Response(html, mimetype="text/html")

    @app.route("/api/health")
    def health():
        return jsonify({"ok": True, "cards": len(get_cards())})

    @app.route("/api/config")
    def cfg_api():
        c = get_cfg()
        return jsonify({"ok": True, "difficulty": c.get("difficulty", "normal"),
                        "difficulty_name": DIFF_NAME.get(c.get("difficulty", "normal"), "普通"),
                        "fx_level": _fnum(c.get("fx_level", 1), 1),
                        "bg_stars": bool(c.get("bg_stars", True)),
                        "bg_mode": str(c.get("bg_mode") or "pixel"),
                        "bg_file": str(c.get("bg_file") or ""),
                        "bg_speed": _fnum(c.get("bg_speed", 45), 45),
                        "bg_alpha": _fnum(c.get("bg_alpha", 0.88), 0.88),
                        "bg_fit": str(c.get("bg_fit") or "tile")})

    @app.route("/api/cards")
    def cards_api():
        return jsonify({"ok": True, "cards": get_cards()})

    @app.route("/api/music")
    def music_list():
        c = get_cfg()
        files = list_music(c.get("music_dir"))
        return jsonify({"ok": True, "files": files,
                        "enabled": bool(c.get("music_enabled", True)),
                        "volume": max(0, min(1, _fnum(c.get("music_volume"), .45))),
                        "shuffle": bool(c.get("music_shuffle", True))})

    @app.route("/api/music/<path:name>")
    def music_file(name):
        """流式返回音乐文件，支持断点续传（Range），手机也能边下边听。"""
        from flask import send_from_directory, abort
        d = music_dir(get_cfg().get("music_dir"))
        safe = os.path.basename(name)
        p = os.path.join(d, safe)
        if not os.path.isfile(p):
            abort(404)
        return send_from_directory(d, safe, conditional=True)

    @app.route("/api/bg")
    def bg_list():
        """背景图列表（控制台导入到 bg/ 目录，全服共享）。"""
        files = list_bg(get_cfg().get("bg_dir"))
        cur = str(get_cfg().get("bg_file") or "")
        return jsonify({"ok": True, "files": files, "current": cur})

    @app.route("/api/bg/<path:name>")
    def bg_file(name):
        from flask import send_from_directory, abort
        d = bg_dir(get_cfg().get("bg_dir"))
        safe = os.path.basename(name)
        if not os.path.isfile(os.path.join(d, safe)):
            abort(404)
        return send_from_directory(d, safe, conditional=True)

    @app.route("/api/event", methods=["POST"])
    def event_api():
        d = request.get_json(silent=True) or {}
        ip = (request.headers.get("X-Forwarded-For", request.remote_addr) or "?").split(",")[0].strip()
        log_q.put({"time": now(), "category": "游戏", "ip": ip, "device": parse_device(request.user_agent.string),
                   "ua": request.user_agent.string or "", "path": str(d.get("type") or "event"),
                   "status": "-", "note": str(d.get("text") or "")[:200]})
        return jsonify({"ok": True})

    @app.route("/api/leaderboard")
    def lb_get():
        with lb_lock:
            return jsonify({"ok": True, "list": load_lb()})

    @app.route("/api/run", methods=["POST"])
    def begin_run():
        d = request.get_json()
        difficulty = d.get("difficulty")
        if difficulty not in DIFF_NAME:
            return jsonify(ok=False, error="难度无效"), 400
        t = time.monotonic()
        with lb_lock:
            for rid in list(runs):
                if t - runs[rid]["start"] > 86400:
                    del runs[rid]
            if len(runs) >= 2000:
                return jsonify(ok=False, error="战绩服务繁忙"), 503
            rid = secrets.token_urlsafe(24)
            runs[rid] = {"start": t, "difficulty": difficulty}
        return jsonify(ok=True, run_id=rid)

    @app.route("/api/score", methods=["POST"])
    def score_api():
        d = request.get_json(silent=True) or {}
        limits = {"score": (0, 2_000_000_000), "wave": (1, 10000), "time": (0, 86400),
                  "graze": (0, 10_000_000), "kills": (0, 2_000_000), "cards": (0, 1000)}
        for field, (low, high) in limits.items():
            if type(d.get(field)) is not int or not low <= d[field] <= high:
                return jsonify(ok=False, error=f"{field} 必须是范围内的整数"), 400
        name = d.get("name", "飞行员")
        if not isinstance(name, str) or len(name) > 12:
            return jsonify(ok=False, error="署名最多 12 个字符"), 400
        name = "".join(c for c in name if c.isprintable()).strip() or "飞行员"
        rid = d.get("run_id")
        if not isinstance(rid, str):
            return jsonify(ok=False, error="缺少本局凭据"), 400
        with lb_lock:
            run = runs.get(rid)
            if not run or time.monotonic() - run["start"] > 86400:
                return jsonify(ok=False, error="本局凭据已失效，请开始新一局"), 400
            if "result" in run:
                return jsonify(run["result"])
            if d.get("difficulty") != run["difficulty"]:
                return jsonify(ok=False, error="难度与开局设置不一致"), 400
            minimum_time = 15 * ((d["wave"] - 1) - (d["wave"] - 1) // 12)
            if d["time"] > time.monotonic() - run["start"] + 3 or d["time"] + 1 < minimum_time:
                return jsonify(ok=False, error="航行时长或波次不一致"), 400
            rec = {key: d[key] for key in limits}
            rec.update(name=name, difficulty=DIFF_NAME[run["difficulty"]],
                       at=datetime.datetime.now().strftime("%Y-%m-%d %H:%M"))
            arr = load_lb()
            arr.append(rec)
            arr.sort(key=lambda r: -r["score"])
            limit = max(1, min(100, int(_fnum(get_cfg().get("max_leaderboard"), 20))))
            # 每个难度独立保留记录，避免低难度成绩挤占高难度榜单。
            arr = [r for difficulty in DIFF_NAME.values() for r in [v for v in arr if v.get("difficulty") == difficulty][:limit]]
            try:
                save_lb(arr)
            except OSError:
                return jsonify(ok=False, error="战绩保存失败，请重试"), 503
            same = [r for r in arr if r.get("difficulty") == rec["difficulty"]]
            rank = next((i + 1 for i, r in enumerate(same) if r is rec), 0)
            run["result"] = {"ok": True, "rank": rank, "list": arr}
        log_q.put({"time": now(), "category": "游戏", "ip": (request.remote_addr or "?"), "device": "-", "ua": "-",
                   "path": "结算", "status": rank,
                   "note": f"{rec['name']} 分数{rec['score']} 波次{rec['wave']} 第{rank}名"})
        return jsonify({"ok": True, "rank": rank, "list": arr})
    return app


# ---------------------------------------------------------------- 前端
with open(os.path.join(BASE, "templates", "game.html"), encoding="utf-8") as _page:
    GAME_HTML = _page.read()

# ---------------------------------------------------------------- Tkinter
class App:
    def __init__(self, root):
        self.root = root
        self.cfg = load_cfg()          # ← 记忆性：所有设置读自 bullet_rogue.json
        self.cards = load_cards(lambda: self.cfg.get("cards_dir", "cards"))
        self.server = None
        self.bound_scheme = "http"
        self.bound_port = 8321
        self.bound_host = "127.0.0.1"
        self.thread = None
        self.collapsed = False
        self._save_job = None
        root.title("星隙 · 弹幕肉鸽 · 总控台 v2")
        root.minsize(900, 560)
        geo = self.cfg.get("geometry") or "1080x680"
        try:
            root.geometry(geo)
        except Exception:
            root.geometry("1080x680")
        self.style = ttk.Style()
        try:
            self.style.theme_use("clam")
        except Exception:
            pass
        self.build()
        self.pump()
        root.protocol("WM_DELETE_WINDOW", self.on_close)
        try:
            os.makedirs(music_dir(self.cfg.get("music_dir")), exist_ok=True)
        except Exception:
            pass
        # 回显上次配置 + 可选自动启动
        self.say(f"已载入配置：端口 {self.cfg.get('port')} · 穿透 {self.cfg.get('sakura_public_url') or '未设置'} · "
                 f"难度 {DIFF_NAME.get(self.cfg.get('difficulty'), '普通')}", "系统")
        self.refresh_music(); self.refresh_fx(); self.refresh_bg()
        if self.cfg.get("autostart"):
            self.root.after(300, self.start)

    # ---------------- UI ----------------
    def build(self):
        f = ("Microsoft YaHei", 10)
        fb = ("Microsoft YaHei", 10, "bold")
        main = tk.Frame(self.root, bg="#08121e")
        main.pack(fill="both", expand=True)

        # 左：控制
        self.left = tk.Frame(main, bg="#0f2030", width=330)
        self.left.pack(side="left", fill="y")
        self.left.pack_propagate(False)
        tk.Label(self.left, text="弹 幕 肉 鸽 · 总 控", bg="#0f2030", fg="#9cddcf",
                 font=("Microsoft YaHei", 14, "bold")).pack(pady=(12, 4))
        tk.Label(self.left, text="BULLET ROGUE · 打飞机 × 抽卡构筑", bg="#0f2030", fg="#7796a8",
                 font=("Microsoft YaHei", 8)).pack(pady=(0, 10))

        box = tk.Frame(self.left, bg="#0f2030")
        box.pack(fill="x", padx=14)
        self.v_host = tk.StringVar(value=self.cfg.get("host", "127.0.0.1"))
        self.v_port = tk.StringVar(value=str(self.cfg.get("port", "8321")))
        self.v_pub = tk.StringVar(value=self.cfg.get("sakura_public_url", ""))
        self.v_dir = tk.StringVar(value=self.cfg.get("cards_dir", "cards"))
        self.v_https = tk.BooleanVar(value=bool(self.cfg.get("https")))
        self.v_open = tk.BooleanVar(value=bool(self.cfg.get("auto_open")))
        self.v_diff = tk.StringVar(value=self.cfg.get("difficulty", "normal"))
        self.v_auto = tk.BooleanVar(value=bool(self.cfg.get("autostart")))
        self.v_mdir = tk.StringVar(value=self.cfg.get("music_dir", "music"))
        self.v_men = tk.BooleanVar(value=bool(self.cfg.get("music_enabled", True)))
        self.v_mvol = tk.DoubleVar(value=_fnum(self.cfg.get("music_volume"), .45))
        self.v_mshf = tk.BooleanVar(value=bool(self.cfg.get("music_shuffle", True)))
        self.v_fx = tk.IntVar(value=int(_fnum(self.cfg.get("fx_level"), 1)))
        self.v_bg = tk.BooleanVar(value=bool(self.cfg.get("bg_stars", True)))
        self.v_bmode = tk.StringVar(value=str(self.cfg.get("bg_mode") or "pixel"))
        self.v_bdir = tk.StringVar(value=str(self.cfg.get("bg_dir") or "bg"))
        self.v_bfile = tk.StringVar(value=str(self.cfg.get("bg_file") or ""))
        self.v_bspd = tk.DoubleVar(value=_fnum(self.cfg.get("bg_speed", 45), 45))
        self.v_balpha = tk.DoubleVar(value=_fnum(self.cfg.get("bg_alpha", 0.88), 0.88))
        self.v_bfit = tk.StringVar(value=("cover" if self.cfg.get("bg_fit") == "cover" else "tile"))

        def row(label, var, w=18, tip=""):
            r = tk.Frame(box, bg="#0f2030"); r.pack(fill="x", pady=3)
            tk.Label(r, text=label, bg="#0f2030", fg="#8ca9b8", font=f, width=9, anchor="w").pack(side="left")
            e = tk.Entry(r, textvariable=var, bg="#193344", fg="#e2eff1", insertbackground="#e2eff1",
                         relief="flat", font=f, width=w)
            e.pack(side="left", fill="x", expand=True, ipady=4)
            if tip:
                tk.Label(box, text=tip, bg="#0f2030", fg="#6e8f9f", font=("Microsoft YaHei", 8),
                         anchor="w").pack(fill="x")
            return e

        row("监听地址", self.v_host)
        row("端口", self.v_port)
        row("穿透地址", self.v_pub, tip="SakuraFRP 等内网穿透给的域名:端口，如 frp-put.com:36166")
        row("卡牌目录", self.v_dir)
        row("音乐目录", self.v_mdir)
        # 记忆性：任何输入改动都立即落盘（防抖 0.6s），关窗后再开原样回来
        for v in (self.v_host, self.v_port, self.v_pub, self.v_dir, self.v_mdir,
                  self.v_https, self.v_open, self.v_diff, self.v_auto,
                  self.v_men, self.v_mvol, self.v_mshf, self.v_fx, self.v_bg,
                  self.v_bmode, self.v_bdir, self.v_bfile, self.v_bspd, self.v_balpha, self.v_bfit):
            v.trace_add("write", lambda *a: self.save_conf_debounced())
        self.v_fx.trace_add("write", lambda *a: self.refresh_fx())
        self.v_bg.trace_add("write", lambda *a: self.refresh_fx())
        self.v_bmode.trace_add("write", lambda *a: (self.refresh_bg(), self.refresh_fx()))
        self.v_bdir.trace_add("write", lambda *a: self.refresh_bg())
        self.v_balpha.trace_add("write", lambda *a: self.refresh_bg())
        self.v_bspd.trace_add("write", lambda *a: self.refresh_bg())

        # ---- 画面面板：发光特效开关（关掉最干净最流畅） ----
        vp = tk.LabelFrame(self.left, text=" 画面（发光特效 / 背景） ", bg="#0f2030",
                           fg="#9cddcf", font=("Microsoft YaHei", 9), relief="flat")
        vp.pack(fill="x", padx=14, pady=(10, 4))
        r1 = tk.Frame(vp, bg="#0f2030"); r1.pack(fill="x", pady=3)
        tk.Label(r1, text="发光特效", bg="#0f2030", fg="#8ca9b8", font=f, width=9,
                 anchor="w").pack(side="left")
        fxbox = tk.Frame(r1, bg="#0f2030"); fxbox.pack(side="left", fill="x", expand=True)
        for txt, val in (("关闭", 0), ("柔和", 1), ("华丽", 2)):
            tk.Radiobutton(fxbox, text=txt, variable=self.v_fx, value=val, bg="#0f2030",
                           fg="#e2eff1", selectcolor="#3a2c1a", activebackground="#0f2030",
                           activeforeground="#9cddcf",
                           font=("Microsoft YaHei", 9)).pack(side="left", padx=(0, 8))
        tk.Checkbutton(vp, text="星空背景（关掉则纯黑底 + 简笔星点，最省性能）", variable=self.v_bg,
                       bg="#0f2030", fg="#e2eff1", selectcolor="#3a2c1a",
                       activebackground="#0f2030", activeforeground="#9cddcf",
                       font=("Microsoft YaHei", 9), anchor="w",
                       justify="left").pack(fill="x", pady=2)
        self.fx_info = tk.Label(vp, text="", bg="#0f2030", fg="#6e8f9f",
                                font=("Microsoft YaHei", 8), anchor="w", justify="left")
        self.fx_info.pack(fill="x")

        # ---- 背景（模式 + 自定义图片导入） ----
        bp = tk.LabelFrame(self.left, text=" 背景（像素点阵 / 深空星域 / 自定义图片） ",
                           bg="#0f2030", fg="#9cddcf", font=("Microsoft YaHei", 9), relief="flat")
        bp.pack(fill="x", padx=14, pady=(4, 4))
        rb = tk.Frame(bp, bg="#0f2030"); rb.pack(fill="x", pady=2)
        tk.Label(rb, text="模式", bg="#0f2030", fg="#8ca9b8", font=f, width=9,
                 anchor="w").pack(side="left")
        for txt, val in (("像素", "pixel"), ("星空", "star"), ("自定义", "image"), ("纯黑", "off")):
            tk.Radiobutton(rb, text=txt, variable=self.v_bmode, value=val, bg="#0f2030",
                           fg="#e2eff1", selectcolor="#3a2c1a", activebackground="#0f2030",
                           activeforeground="#9cddcf",
                           font=("Microsoft YaHei", 9)).pack(side="left", padx=(0, 6))
        bb = tk.Frame(bp, bg="#0f2030"); bb.pack(fill="x", pady=2)
        tk.Button(bb, text="＋ 导入图片", command=self.import_bg, bg="#27594f", fg="#e2eff1",
                  relief="flat", font=("Microsoft YaHei", 9),
                  activebackground="#4a3a29").pack(side="left", ipady=3, padx=2)
        tk.Button(bb, text="用作背景", command=self.use_bg, bg="#193344", fg="#c9bda6",
                  relief="flat", font=("Microsoft YaHei", 9)).pack(side="left", ipady=3, padx=2)
        tk.Button(bb, text="删除", command=self.del_bg, bg="#5a2a22", fg="#e2eff1",
                  relief="flat", font=("Microsoft YaHei", 9)).pack(side="left", ipady=3, padx=2)
        tk.Button(bb, text="打开目录", command=self.open_bg_dir, bg="#193344", fg="#c9bda6",
                  relief="flat", font=("Microsoft YaHei", 9)).pack(side="left", ipady=3, padx=2)
        self.bg_lb = tk.Listbox(bp, height=3, bg="#1b1611", fg="#c9bda6", relief="flat",
                                font=("Consolas", 9), selectbackground="#3a2c1a",
                                selectforeground="#9cddcf", highlightthickness=0)
        self.bg_lb.pack(fill="x", pady=2)
        self.bg_lb.bind("<<ListboxSelect>>", lambda e: self.use_bg(silent=True))
        sb = tk.Frame(bp, bg="#0f2030"); sb.pack(fill="x", pady=2)
        tk.Label(sb, text="速度", bg="#0f2030", fg="#8ca9b8", font=("Microsoft YaHei", 9)).pack(side="left")
        tk.Scale(sb, variable=self.v_bspd, from_=0, to=160, resolution=5, orient="horizontal",
                 length=76, bg="#0f2030", fg="#e2eff1", troughcolor="#193344",
                 highlightthickness=0, bd=0, showvalue=0).pack(side="left")
        tk.Label(sb, text="亮度", bg="#0f2030", fg="#8ca9b8", font=("Microsoft YaHei", 9)).pack(side="left")
        tk.Scale(sb, variable=self.v_balpha, from_=0.3, to=1.0, resolution=0.02, orient="horizontal",
                 length=76, bg="#0f2030", fg="#e2eff1", troughcolor="#193344",
                 highlightthickness=0, bd=0, showvalue=0).pack(side="left")
        for txt, val in (("平铺", "tile"), ("铺满", "cover")):
            tk.Radiobutton(sb, text=txt, variable=self.v_bfit, value=val, bg="#0f2030",
                           fg="#e2eff1", selectcolor="#3a2c1a", activebackground="#0f2030",
                           activeforeground="#9cddcf",
                           font=("Microsoft YaHei", 9)).pack(side="left", padx=(2, 0))
        self.bg_info = tk.Label(bp, text="", bg="#0f2030", fg="#6e8f9f",
                                font=("Microsoft YaHei", 8), anchor="w", justify="left")
        self.bg_info.pack(fill="x")

        # ---- 音乐面板 ----
        mp = tk.LabelFrame(self.left, text=" 背景音乐（客户端进服自动播放） ", bg="#0f2030",
                           fg="#9cddcf", font=("Microsoft YaHei", 9), relief="flat")
        mp.pack(fill="x", padx=14, pady=(10, 4))
        b = tk.Frame(mp, bg="#0f2030"); b.pack(fill="x", pady=4)
        tk.Button(b, text="＋ 导入音乐", command=self.import_music, bg="#27594f", fg="#e2eff1",
                  relief="flat", font=("Microsoft YaHei", 9), activebackground="#4a3a29").pack(side="left", ipady=4, padx=2)
        tk.Button(b, text="刷新", command=self.refresh_music, bg="#193344", fg="#c9bda6",
                  relief="flat", font=("Microsoft YaHei", 9)).pack(side="left", ipady=4, padx=2)
        tk.Button(b, text="删除选中", command=self.del_music, bg="#5a2a22", fg="#e2eff1",
                  relief="flat", font=("Microsoft YaHei", 9)).pack(side="left", ipady=4, padx=2)
        tk.Button(b, text="打开目录", command=self.open_music_dir, bg="#193344", fg="#c9bda6",
                  relief="flat", font=("Microsoft YaHei", 9)).pack(side="left", ipady=4, padx=2)
        lb = tk.Frame(mp, bg="#0f2030"); lb.pack(fill="x", pady=2)
        self.music_lb = tk.Listbox(lb, height=4, bg="#1b1611", fg="#c9bda6", relief="flat",
                                   font=("Consolas", 9), selectbackground="#3a2c1a",
                                   selectforeground="#9cddcf", highlightthickness=0)
        self.music_lb.pack(fill="x")
        v = tk.Frame(mp, bg="#0f2030"); v.pack(fill="x", pady=3)
        tk.Checkbutton(v, text="启用", variable=self.v_men, bg="#0f2030", fg="#e2eff1",
                       selectcolor="#3a2c1a", activebackground="#0f2030",
                       font=("Microsoft YaHei", 9)).pack(side="left")
        tk.Checkbutton(v, text="随机", variable=self.v_mshf, bg="#0f2030", fg="#e2eff1",
                       selectcolor="#3a2c1a", activebackground="#0f2030",
                       font=("Microsoft YaHei", 9)).pack(side="left")
        tk.Label(v, text="音量", bg="#0f2030", fg="#8ca9b8", font=("Microsoft YaHei", 9)).pack(side="left")
        tk.Scale(v, variable=self.v_mvol, from_=0, to=1, resolution=0.05, orient="horizontal",
                 length=90, bg="#0f2030", fg="#e2eff1", troughcolor="#193344",
                 highlightthickness=0, bd=0, showvalue=0).pack(side="left")
        self.music_info = tk.Label(mp, text="", bg="#0f2030", fg="#6e8f9f",
                                   font=("Microsoft YaHei", 8), anchor="w")
        self.music_info.pack(fill="x")

        r = tk.Frame(box, bg="#0f2030"); r.pack(fill="x", pady=3)
        tk.Label(r, text="难度", bg="#0f2030", fg="#8ca9b8", font=f, width=8, anchor="w").pack(side="left")
        for k, n in DIFF_NAME.items():
            tk.Radiobutton(r, text=n, variable=self.v_diff, value=k, bg="#0f2030", fg="#e2eff1",
                           selectcolor="#3a2c1a", activebackground="#0f2030", font=f,
                           command=self.save_conf).pack(side="left")

        r = tk.Frame(box, bg="#0f2030"); r.pack(fill="x", pady=3)
        cb1 = tk.Checkbutton(r, text="HTTPS(自签)", variable=self.v_https, bg="#0f2030", fg="#e2eff1",
                             selectcolor="#3a2c1a", activebackground="#0f2030", font=f)
        cb1.pack(side="left")
        if not HAS_CRYPTO:
            cb1.config(state="disabled")
        tk.Checkbutton(r, text="自动开浏览器", variable=self.v_open, bg="#0f2030", fg="#e2eff1",
                       selectcolor="#3a2c1a", activebackground="#0f2030", font=f).pack(side="left")
        r2 = tk.Frame(box, bg="#0f2030"); r2.pack(fill="x", pady=3)
        tk.Checkbutton(r2, text="启动控制台时自动开服务", variable=self.v_auto, bg="#0f2030", fg="#e2eff1",
                       selectcolor="#3a2c1a", activebackground="#0f2030", font=f).pack(side="left")

        # 按钮
        btns = tk.Frame(self.left, bg="#0f2030")
        btns.pack(fill="x", padx=14, pady=(12, 6))
        self.btn_run = tk.Button(btns, text="启 动 服 务", command=self.toggle, bg="#27594f", fg="#e2eff1",
                                 relief="flat", font=fb, activebackground="#4a3a29")
        self.btn_run.pack(fill="x", ipady=7)
        grid = tk.Frame(self.left, bg="#0f2030")
        grid.pack(fill="x", padx=14, pady=4)
        for i, (t, c) in enumerate([("打开游戏页", self.open_web), ("复制地址", self.copy_addr),
                                    ("手机扫码", self.qr_code), ("打开穿透地址", self.open_public),
                                    ("扫描卡牌", self.rescan), ("生成卡牌模板", self.gen_card_tpl),
                                    ("保存配置", self.save_conf), ("清空日志", self.clear_log),
                                    ("导出日志", self.dump_log), ("战绩清零", self.clear_lb)]):
            b = tk.Button(grid, text=t, command=c, bg="#193344", fg="#c9bda6", relief="flat",
                          font=("Microsoft YaHei", 9), activebackground="#3a2c1a")
            b.grid(row=i // 2, column=i % 2, sticky="ew", padx=2, pady=2, ipady=5)
            grid.columnconfigure(i % 2, weight=1)

        # 状态
        self.stat = tk.Label(self.left, text="状态：未启动", bg="#193344", fg="#8ca9b8",
                             font=("Microsoft YaHei", 9), wraplength=300, justify="left", anchor="w")
        self.stat.pack(fill="x", padx=14, pady=(10, 6), ipady=6)
        self.info = tk.Label(self.left, text="", bg="#0f2030", fg="#7796a8",
                             font=("Microsoft YaHei", 8), wraplength=300, justify="left", anchor="w")
        self.info.pack(fill="x", padx=14)

        # 折叠
        self.btn_fold = tk.Button(main, text="◀", command=self.fold, bg="#193344", fg="#9cddcf",
                                  relief="flat", font=fb, width=2)
        self.btn_fold.pack(side="left", fill="y")

        # 右：日志
        right = tk.Frame(main, bg="#08121e")
        right.pack(side="left", fill="both", expand=True)
        top = tk.Frame(right, bg="#08121e")
        top.pack(fill="x", padx=10, pady=(10, 4))
        tk.Label(top, text="运行日志 / 访问审计", bg="#08121e", fg="#9cddcf",
                 font=("Microsoft YaHei", 11, "bold")).pack(side="left")
        self.v_filter = tk.StringVar(value="全部")
        cb = ttk.Combobox(top, textvariable=self.v_filter, values=["全部", "访问", "API", "安全", "游戏", "系统"],
                          state="readonly", width=7)
        cb.pack(side="right")
        cb.bind("<<ComboboxSelected>>", lambda e: None)
        # 日志区限高内滚
        wrap = tk.Frame(right, bg="#08121e")
        wrap.pack(fill="both", expand=True, padx=10, pady=6)
        wrap.pack_propagate(False)
        self.log = scrolledtext.ScrolledText(wrap, height=22, bg="#1b1611", fg="#c9bda6", relief="flat",
                                             font=("Consolas", 9), insertbackground="#e2eff1")
        self.log.pack(fill="both", expand=True)
        for k, c in [("访问", "#7796a8"), ("API", "#4aa3ff"), ("安全", "#e74c3c"), ("游戏", "#2e8b57"),
                     ("系统", "#9cddcf")]:
            self.log.tag_config(k, foreground=c)
        self.log.tag_config("time", foreground="#6e8f9f")
        self.log.tag_config("dim", foreground="#67899b")
        self.log.config(state="disabled")
        self.say(f"已加载卡牌 {len(self.cards)} 张；卡牌目录：{self.v_dir.get()}", "系统")

    def fold(self):
        self.collapsed = not self.collapsed
        if self.collapsed:
            self.left.pack_forget(); self.btn_fold.config(text="▶")
        else:
            self.btn_fold.pack_forget()
            self.left.pack(side="left", fill="y")
            self.btn_fold.pack(side="left", fill="y")
            self.btn_fold.config(text="◀")

    # ---------------- 日志 ----------------
    def say(self, text, cat="系统"):
        self.log.config(state="normal")
        self.log.insert("end", f"[{now()}] ", "time")
        self.log.insert("end", f"[{cat}] ", cat)
        self.log.insert("end", text + "\n", cat if cat != "访问" else "dim")
        self.log.see("end")
        self.log.config(state="disabled")

    def pump(self):
        try:
            for _ in range(120):
                r = log_q.get_nowait()
                f = self.v_filter.get()
                if f != "全部" and r.get("category") != f:
                    continue
                self.log.config(state="normal")
                self.log.insert("end", f"[{r['time']}] ", "time")
                self.log.insert("end", f"[{r['category']}] ", r["category"])
                self.log.insert("end", f"{r['ip']} · {r['device']} · {r['path']} · {r['status']}"
                                       + (f" · {r['note']}" if r.get("note") else "") + "\n",
                                r["category"] if r["category"] != "访问" else "dim")
                if int(self.log.index("end-1c").split(".")[0]) > 2500:
                    self.log.delete("1.0", "501.0")
                self.log.see("end")
                self.log.config(state="disabled")
        except queue.Empty:
            pass
        self.root.after(250, self.pump)

    def clear_log(self):
        self.log.config(state="normal"); self.log.delete("1.0", "end"); self.log.config(state="disabled")

    def dump_log(self):
        p = os.path.join(BASE, f"rogue_log_{datetime.datetime.now().strftime('%Y%m%d_%H%M%S')}.txt")
        open(p, "w", encoding="utf-8").write(self.log.get("1.0", "end"))
        self.say(f"日志已导出：{p}", "系统")
        messagebox.showinfo("导出完成", p)

    # ---------------- 服务 ----------------
    def toggle(self):
        if self.server:
            self.stop()
        else:
            self.start()

    def start(self):
        self.save_conf(silent=True)
        host = self.v_host.get().strip() or "0.0.0.0"
        try:
            port = int(self.v_port.get().strip() or 8321)
        except ValueError:
            messagebox.showerror("错误", "端口必须是数字"); return
        app = create_app(lambda: self.cfg, lambda: self.cards)
        ctx = None
        if self.v_https.get():
            c, k = ensure_cert(host_of(self.v_pub.get()))
            if c and k:
                ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
                ctx.load_cert_chain(c, k)
            else:
                self.say("证书不可用（缺 cryptography？），已回退 HTTP", "系统")
        scheme = "https" if ctx else "http"
        try:
            self.server = make_server(host, port, app, ssl_context=ctx, threaded=True)
        except Exception as e:
            messagebox.showerror("启动失败", str(e)); self.server = None; return
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.bound_scheme, self.bound_port = scheme, port
        self.bound_host = host
        self.thread.start()
        url = f"{scheme}://127.0.0.1:{port}/"
        lan = f"{scheme}://{lan_ip()}:{port}/"
        pub = pub_url(self.v_pub.get())
        self.btn_run.config(text="停 止 服 务", bg="#7a2f22")
        self.stat.config(text=f"状态：运行中（{host}:{port}）\n本机：{url}"
                              + (f"\n局域网/手机：{lan}" if host in ("0.0.0.0", "::") else "\n手机访问需监听 0.0.0.0")
                              + (f"\n穿透公网：{pub}" if pub else ""))
        self.info.config(text="把穿透地址发给朋友即可联机访问；改端口后穿透隧道的本地端口要一致。" if pub
                        else "填好穿透地址后，控制台会优先用公网地址（证书也会带上该域名）。")
        mu = len(list_music(self.v_mdir.get()))
        self.say(f"服务启动 {scheme}://{host}:{port}" + (f" · 公网 {pub}" if pub else "")
                 + f" · 音乐 {mu} 首 · 发光特效 {['关闭','柔和','华丽'][int(self.v_fx.get())]}"
                 + f" · 背景 {BG_NAME.get(self.sval(self.v_bmode,'pixel'),'像素点阵')}"
                 + (f"({self.sval(self.v_bfile,'')})" if self.sval(self.v_bmode,'pixel') == 'image' else ""),
                 "系统")
        log_q.put({"time": now(), "category": "系统", "ip": "-", "device": "-", "ua": "-",
                   "path": "listen", "status": "OK", "note": f"{scheme} {host}:{port} {pub}"})
        if self.v_open.get():
            threading.Timer(0.6, lambda: webbrowser.open(pub or url)).start()

    def stop(self):
        try:
            self.server.shutdown()
            self.server.server_close()
        except Exception:
            pass
        self.server = None
        self.btn_run.config(text="启 动 服 务", bg="#27594f")
        self.stat.config(text="状态：已停止")
        self.say("服务已停止", "系统")

    def open_web(self):
        if not self.server:
            self.start(); return
        webbrowser.open(f"{self.bound_scheme}://127.0.0.1:{self.bound_port}/")

    def best_url(self):
        """优先给穿透公网地址（电脑/手机都能直接开），否则局域网地址。"""
        port = self.bound_port if self.server else self.v_port.get().strip() or "8321"
        scheme = self.bound_scheme if self.server else ("https" if self.v_https.get() else "http")
        bound_host = self.bound_host if self.server else self.v_host.get()
        host = lan_ip() if bound_host in ("0.0.0.0", "::") else "127.0.0.1"
        return pub_url(self.v_pub.get()) or f"{scheme}://{host}:{port}"

    def copy_addr(self):
        u = self.best_url()
        self.root.clipboard_clear(); self.root.clipboard_append(u)
        self.say(f"已复制：{u}", "系统")

    def qr_code(self):
        u = self.best_url()
        webbrowser.open("https://api.qrserver.com/v1/create-qr-code/?size=320x320&data="
                        + requests.utils.quote(u, safe=""))
        self.say(f"已打开二维码（{u}），手机扫码即玩", "系统")

    def open_public(self):
        u = self.best_url()
        webbrowser.open(u)
        self.say(f"已打开：{u}", "系统")

    def rescan(self):
        self.cards = load_cards(lambda: self.v_dir.get())
        self.say(f"扫描完成，共 {len(self.cards)} 张卡牌", "系统")

    def gen_card_tpl(self):
        d = self.v_dir.get() or "cards"
        if not os.path.isabs(d):
            d = os.path.join(BASE, d)
        os.makedirs(d, exist_ok=True)
        p = os.path.join(d, "my_card_example.json")
        if not os.path.exists(p):
            json.dump([CARD_TEMPLATE], open(p, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
        self.say(f"模板已生成：{p}", "系统")
        self.rescan()

    def clear_lb(self):
        with lb_lock:
            save_lb([])
        self.say("战绩榜已清零", "系统")

    # ---------------- 音乐 ----------------
    def refresh_fx(self):
        lv = int(self.v_fx.get())
        tip = {0: "关闭：无辉光 / 无冲击环 / 无震屏，最干净最流畅（弹幕数量不变）",
               1: "柔和：保留柔和光晕，冲击环变淡（默认）",
               2: "华丽：辉光全开，光晕更大更亮"}[lv]
        tip += "  ·  背景：" + BG_NAME.get(self.sval(self.v_bmode, "pixel"), "像素点阵")
        tip += "\n客户端刷新页面后生效"
        self.fx_info.config(text=tip)

    def refresh_music(self):
        d = music_dir(self.v_mdir.get())
        os.makedirs(d, exist_ok=True)
        files = list_music(self.v_mdir.get())
        self.music_lb.delete(0, "end")
        for f in files:
            self.music_lb.insert("end", f"{f['name']}   ({f['size']/1048576:.1f} MB)")
        self.music_info.config(text=f"共 {len(files)} 首 · 目录 {d}"
                                    + ("" if files else "（点『导入音乐』把 mp3/wav/ogg/m4a 放进来）"))
        return files

    def refresh_bg(self):
        d = bg_dir(self.v_bdir.get())
        try:
            os.makedirs(d, exist_ok=True)
        except Exception:
            pass
        files = list_bg(self.v_bdir.get())
        self.bg_lb.delete(0, "end")
        for f in files:
            self.bg_lb.insert("end", f"{f['name']}   ({f['size']/1024:.0f} KB)")
        cur = self.sval(self.v_bfile, "")
        for i, f in enumerate(files):
            if f["name"] == cur:
                self.bg_lb.selection_set(i)
                self.bg_lb.see(i)
                break
        mode = self.sval(self.v_bmode, "pixel")
        if self.v_bg.get() != (mode != "off"):
            self.v_bg.set(mode != "off")       # 兼容旧字段 bg_stars
        tip = {"pixel": "像素点阵：8px 网格硬边方块星空，连续滚动的复古背景",
               "star": "深空星域：实时纵深星流、变形云带与循环星尘，随文明变色（默认）",
               "image": "自定义图片：控制台导入的图，垂直滚动循环（最好用上下左右都接得上的无缝图）",
               "off": "纯黑：最省性能"}[mode]
        tip += f"\n图片 {len(files)} 张 · 目录 {d}"
        if mode == "image":
            tip += (f" · 当前 {cur}" if cur else " · 未选图（先在列表里选一张，点『用作背景』）")
        tip += " · 客户端刷新页面生效"
        self.bg_info.config(text=tip)
        return files

    def import_bg(self):
        from tkinter import filedialog
        paths = filedialog.askopenfilenames(
            title="选择背景图片（可多选，建议找上下/左右无缝拼接的图）",
            filetypes=[("图片文件", "*.png *.jpg *.jpeg *.webp *.gif *.bmp"), ("所有文件", "*.*")])
        if not paths:
            return
        d = bg_dir(self.v_bdir.get())
        os.makedirs(d, exist_ok=True)
        ok = 0
        for p in paths:
            try:
                dst = os.path.join(d, os.path.basename(p))
                if os.path.abspath(p) != os.path.abspath(dst):
                    shutil.copy2(p, dst)
                ok += 1
            except Exception as e:
                self.say(f"导入失败 {os.path.basename(p)}：{e}", "系统")
        self.refresh_bg()
        if ok and self.sval(self.v_bmode, "pixel") != "image":
            self.v_bmode.set("image")          # 导入即切到自定义图，所见即所得
        if ok and not self.sval(self.v_bfile, ""):
            files = list_bg(self.v_bdir.get())
            if files:
                self.v_bfile.set(files[0]["name"])
        self.say(f"已导入 {ok} 张背景图 → {d}（客户端刷新页面即可看到）", "系统")

    def use_bg(self, silent=False):
        sel = self.bg_lb.curselection()
        if not sel:
            if not silent:
                messagebox.showinfo("提示", "先在列表里选中一张图片")
            return
        name = self.bg_lb.get(sel[0]).split("   (")[0]
        self.v_bfile.set(name)
        if self.sval(self.v_bmode, "pixel") != "image":
            self.v_bmode.set("image")
        self.refresh_bg()
        if not silent:
            self.say(f"背景图已设为：{name}", "系统")

    def del_bg(self):
        sel = self.bg_lb.curselection()
        if not sel:
            messagebox.showinfo("提示", "先在列表里选中一张图片")
            return
        name = self.bg_lb.get(sel[0]).split("   (")[0]
        p = os.path.join(bg_dir(self.v_bdir.get()), name)
        try:
            os.remove(p)
            if self.sval(self.v_bfile, "") == name:
                self.v_bfile.set("")
            self.say(f"已删除背景图：{name}", "系统")
        except Exception as e:
            messagebox.showerror("错误", str(e))
        self.refresh_bg()

    def open_bg_dir(self):
        d = bg_dir(self.v_bdir.get())
        os.makedirs(d, exist_ok=True)
        try:
            os.startfile(d)          # Windows
        except Exception:
            try:
                subprocess.Popen(["xdg-open", d])
            except Exception:
                self.say(f"背景目录：{d}", "系统")

    def import_music(self):
        from tkinter import filedialog
        paths = filedialog.askopenfilenames(
            title="选择音乐文件（可多选）",
            filetypes=[("音频文件", "*.mp3 *.wav *.ogg *.m4a *.flac *.aac *.opus"), ("所有文件", "*.*")])
        if not paths:
            return
        d = music_dir(self.v_mdir.get())
        os.makedirs(d, exist_ok=True)
        ok = 0
        for p in paths:
            try:
                dst = os.path.join(d, os.path.basename(p))
                if os.path.abspath(p) != os.path.abspath(dst):
                    shutil.copy2(p, dst)
                ok += 1
            except Exception as e:
                self.say(f"导入失败 {os.path.basename(p)}：{e}", "系统")
        self.refresh_music()
        self.say(f"已导入 {ok} 首音乐 → {d}（客户端刷新页面即可听到）", "系统")

    def del_music(self):
        sel = self.music_lb.curselection()
        if not sel:
            messagebox.showinfo("提示", "先在列表里选中一首")
            return
        name = self.music_lb.get(sel[0]).split("   (")[0]
        p = os.path.join(music_dir(self.v_mdir.get()), name)
        try:
            os.remove(p)
            self.say(f"已删除：{name}", "系统")
        except Exception as e:
            messagebox.showerror("错误", str(e))
        self.refresh_music()

    def open_music_dir(self):
        d = music_dir(self.v_mdir.get())
        os.makedirs(d, exist_ok=True)
        try:
            os.startfile(d)          # Windows
        except Exception:
            try:
                subprocess.Popen(["xdg-open", d])
            except Exception:
                self.say(f"音乐目录：{d}", "系统")

    @staticmethod
    def sval(var, default=""):
        """安全取 StringVar：任何异常/非字符串都回落到默认值，保证配置可序列化。"""
        try:
            v = var.get()
            v = str(v).strip() if isinstance(v, (str, int, float)) else ""
        except Exception:
            v = ""
        return v or default

    def save_conf(self, silent=False):
        self.cfg.update({"host": self.sval(self.v_host, "127.0.0.1"), "port": self.sval(self.v_port, "8321"),
                         "https": bool(self.v_https.get()),
                         "sakura_public_url": self.sval(self.v_pub, ""),
                         "cards_dir": self.sval(self.v_dir, "cards"), "auto_open": bool(self.v_open.get()),
                         "difficulty": self.sval(self.v_diff, "normal"), "autostart": bool(self.v_auto.get()),
                         "music_dir": self.sval(self.v_mdir, "music"),
                         "music_enabled": bool(self.v_men.get()),
                         "music_volume": _fnum(self.v_mvol.get(), 0.45),
                         "music_shuffle": bool(self.v_mshf.get()),
                         "fx_level": int(self.v_fx.get()),
                         "bg_stars": bool(self.v_bg.get()),
                         "bg_mode": self.sval(self.v_bmode, "pixel"),
                         "bg_dir": self.sval(self.v_bdir, "bg"),
                         "bg_file": self.sval(self.v_bfile, ""),
                         "bg_speed": _fnum(self.v_bspd.get(), 45),
                         "bg_alpha": _fnum(self.v_balpha.get(), 0.88),
                         "bg_fit": ("cover" if self.sval(self.v_bfit, "tile") == "cover" else "tile")})
        try:
            g = self.root.geometry()
            if isinstance(g, str) and "x" in g:
                self.cfg["geometry"] = g
        except Exception:
            pass
        save_cfg(self.cfg)
        if not silent:
            self.say("配置已保存（下次打开自动恢复）", "系统")

    def save_conf_debounced(self):
        """输入即存盘（防抖），保证控制台有记忆性。"""
        if self._save_job:
            try:
                self.root.after_cancel(self._save_job)
            except Exception:
                pass
        self._save_job = self.root.after(600, lambda: self.save_conf(silent=True))

    def on_close(self):
        try:
            if self.server:
                self.server.shutdown()
        except Exception:
            pass
        self.save_conf(silent=True)
        self.root.destroy()


def cli_mode(overrides=None):
    """无 GUI 环境（服务器 / 纯终端）：直接起服务并把日志打到终端。"""
    cfg = load_cfg()
    cfg.update(overrides or {})
    cards = load_cards(lambda: cfg.get("cards_dir", "cards"))
    app = create_app(lambda: cfg, lambda: cards)
    port = int(cfg.get("port") or 8321)
    host = cfg.get("host") or "127.0.0.1"
    ctx = None
    if cfg.get("https"):
        c, k = ensure_cert(host_of(cfg.get("sakura_public_url")))
        if c and k:
            ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(c, k)
    scheme = "https" if ctx else "http"
    srv = make_server(host, port, app, ssl_context=ctx, threaded=True)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    print("=" * 56, flush=True)
    print(" 弹幕肉鸽 · BULLET ROGUE", flush=True)
    print(f" 卡牌池：{len(cards)} 张    难度：{DIFF_NAME.get(cfg.get('difficulty'), '普通')}"
          f"    音乐：{len(list_music(cfg.get('music_dir')))} 首")
    print(f" 发光特效：{['关闭','柔和','华丽'][int(_fnum(cfg.get('fx_level'), 1))]}"
          f"    背景：{BG_NAME.get(str(cfg.get('bg_mode') or 'pixel'), '像素点阵')}"
          + (f"（{cfg.get('bg_file')}）" if str(cfg.get('bg_mode')) == 'image' else ""))
    print(f" 本机：{scheme}://127.0.0.1:{port}/")
    print(f" 同局域网/手机：{scheme}://{lan_ip()}:{port}/")
    if cfg.get("sakura_public_url"):
        print(f" 穿透公网：{pub_url(cfg.get('sakura_public_url'))}  ← 手机/朋友用这个")
    print(" Ctrl+C 停止")
    print("=" * 56, flush=True)
    try:
        while True:
            try:
                r = log_q.get(timeout=.5)
                print(f"[{r['time']}][{r['category']}] {r['ip']} {r['device']} {r['path']} "
                      f"{r['status']}" + (f" | {r['note']}" if r.get("note") else ""))
            except queue.Empty:
                pass
    except KeyboardInterrupt:
        print("\n已停止")
        srv.shutdown()


def main():
    import argparse
    parser = argparse.ArgumentParser(description="星隙 · 弹幕肉鸽")
    parser.add_argument("--cli", action="store_true", help="不打开桌面控制台")
    parser.add_argument("--port", type=int, help="临时覆盖服务端口")
    parser.add_argument("--host", help="临时覆盖监听地址")
    args = parser.parse_args()
    if args.cli or not HAS_TK:
        overrides = {k: v for k, v in {"port": args.port, "host": args.host}.items() if v is not None}
        cli_mode(overrides)
        return
    if not HAS_TK:
        print("未检测到 tkinter，进入命令行模式（无控制台窗口）。")
        cli_mode(); return
    root = tk.Tk()
    App(root)
    root.mainloop()


if __name__ == "__main__":
    main()
