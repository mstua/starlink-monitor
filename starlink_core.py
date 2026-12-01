"""
Ядро Starlink Monitor: опитування антени, розбір статусу, переклади, журнал подій.
Використовується і віджетом (Windows/macOS), і застосунком у рядку меню macOS.
"""
import os
import sys
import threading
import time
from collections import deque
from datetime import datetime

try:
    import starlink_grpc
    from google.protobuf.json_format import MessageToDict
except ImportError:  # бібліотеку не встановлено
    starlink_grpc = None

DISH = "192.168.100.1:9200"
POLL_SEC = 3
HISTORY = 60
LOG_KEEP = 20

# ---------- кольори (спільні для всіх інтерфейсів) ----------
GREEN = "#5ac46a"
YELLOW = "#ffc53d"
RED = "#e5484d"
BLUE = "#7fb2ff"
GREY = "#4a4a50"

# ---------- переклади ----------
STATE_NAMES = {
    "CONNECTED": ("Онлайн", GREEN),
    "BOOTING": ("Завантаження", BLUE),
    "SEARCHING": ("Пошук супутників", BLUE),
    "NO_SCHEDULE": ("Пошук супутників", BLUE),
    "ACTUATOR_ACTIVITY": ("Орієнтування", BLUE),
    "CABLE_RESET": ("Скидання кабелю", YELLOW),
    "STOWED": ("Складена", YELLOW),
    "SLEEPING": ("Сплячий режим", YELLOW),
    "THERMAL_SHUTDOWN": ("Перегрів", RED),
    "NO_SATS": ("Немає супутників", RED),
    "OBSTRUCTED": ("Перешкоди", RED),
    "NO_DOWNLINK": ("Немає сигналу", RED),
    "NO_PINGS": ("Немає пінгів", RED),
    "MOVING_WHILE_NOT_ALLOWED": ("Рух заборонено", RED),
    "UNKNOWN": ("Невідомий стан", YELLOW),
}

STATE_HINTS = {
    "BOOTING": "Антена запускається після ввімкнення",
    "SEARCHING": "Антена шукає супутники та розклад зв'язку",
    "ACTUATOR_ACTIVITY": "Приводи повертають антену в робоче положення",
    "CABLE_RESET": "Перевірте кабель між антеною та роутером",
    "STOWED": "Антену складено — розкладіть у застосунку",
    "SLEEPING": "Увімкнено розклад сну антени",
    "THERMAL_SHUTDOWN": "Антену вимкнено через перегрів",
    "NO_SATS": "У полі зору немає доступних супутників",
    "OBSTRUCTED": "Небо перекривають дерева, будівлі тощо",
    "NO_DOWNLINK": "Немає сигналу від супутника",
    "NO_PINGS": "Мережа Starlink не відповідає",
    "MOVING_WHILE_NOT_ALLOWED": "Тариф не дозволяє роботу в русі",
}

ALERT_NAMES = {
    "motors_stuck": "Мотори заклинило",
    "thermal_throttle": "Перегрів — швидкість обмежено",
    "thermal_shutdown": "Перегрів — антену вимкнено",
    "mast_not_near_vertical": "Щогла стоїть не вертикально",
    "unexpected_location": "Неочікуване місцезнаходження",
    "slow_ethernet_speeds": "Повільне з'єднання Ethernet",
    "slow_ethernet_speeds_100": "Ethernet працює лише на 100 Мбіт/с",
    "roaming": "Роумінг",
    "install_pending": "Оновлення ПЗ готове до встановлення",
    "is_heating": "Увімкнено підігрів (сніг/лід)",
    "power_supply_thermal_throttle": "Перегрів блока живлення",
    "is_power_save_idle": "Режим енергозбереження",
    "moving_while_not_mobile": "Рух без мобільного тарифу",
    "moving_too_fast_for_policy": "Занадто висока швидкість руху",
    "dbf_telem_stale": "Застаріла телеметрія",
    "low_motor_current": "Низький струм моторів",
    "lower_signal_than_predicted": "Сигнал слабший за очікуваний",
    "obstruction_map_reset": "Карту перешкод скинуто",
}

DISABLEMENT = {
    "NO_ACTIVE_ACCOUNT": "Немає активного акаунта",
    "TOO_FAR_FROM_SERVICE_ADDRESS": "Далеко від адреси обслуговування",
    "IN_OCEAN": "Потрібен морський тариф",
    "BLOCKED_COUNTRY": "Країну заблоковано",
    "DATA_OVERAGE_SANDBOX_POLICY": "Вичерпано ліміт даних",
    "CELL_IS_DISABLED": "Сота вимкнена",
    "ROAMING_RESTRICTED": "Роумінг обмежено",
    "UNKNOWN_LOCATION": "Невідоме місцезнаходження",
    "ACCOUNT_DISABLED": "Акаунт вимкнено",
    "UNSUPPORTED_VERSION": "Непідтримувана версія ПЗ",
    "MOVING_TOO_FAST_FOR_POLICY": "Занадто висока швидкість руху",
    "UNDER_AVIATION_FLYOVER_LIMITS": "Авіаційні обмеження",
    "BLOCKED_AREA": "Зону заблоковано",
}

SW_UPDATE = {
    "FETCHING": "Завантаження оновлення",
    "PRE_CHECK": "Перевірка оновлення",
    "WRITING": "Встановлення оновлення",
    "POST_CHECK": "Перевірка після встановлення",
    "REBOOT_REQUIRED": "Потрібне перезавантаження",
    "FAULTED": "Помилка оновлення",
    "DISABLED": "Оновлення вимкнено",
}

ATTITUDE = {
    "FILTER_RESET": ("Скидання", YELLOW),
    "FILTER_UNCONVERGED": ("Визначається…", BLUE),
    "FILTER_CONVERGED": ("Визначено", GREEN),
    "FILTER_FAULTED": ("Помилка", RED),
    "FILTER_INVALID": ("Недійсна", RED),
}


# ---------- допоміжне ----------
def num(v, default=None):
    """MessageToDict повертає int64 як рядки — приводимо до числа."""
    try:
        return float(v)
    except (TypeError, ValueError):
        return default


def fmt_dur(sec):
    if sec is None:
        return "—"
    sec = int(sec)
    d, sec = divmod(sec, 86400)
    h, sec = divmod(sec, 3600)
    m, s = divmod(sec, 60)
    if d:
        return f"{d} д {h} год"
    if h:
        return f"{h} год {m} хв"
    return f"{m} хв {s} с"


def fmt_mbps(bps):
    return "—" if bps is None else f"{bps / 1e6:.1f}"


def log_path():
    """Файл журналу в теці користувача (у зібраному застосунку тека програми лише для читання)."""
    if sys.platform == "darwin":
        base = os.path.expanduser("~/Library/Logs/Starlink Monitor")
    elif os.name == "nt":
        base = os.path.join(os.environ.get("APPDATA", os.path.expanduser("~")), "Starlink Monitor")
    else:
        base = os.path.expanduser("~/.local/share/starlink-monitor")
    try:
        os.makedirs(base, exist_ok=True)
    except OSError:
        base = os.path.expanduser("~")
    return os.path.join(base, "starlink_log.txt")


def parse(d):
    """Розбирає сирий статус антени. Усі поля — із запасом на відсутність
    (різні прошивки віддають різний набір)."""
    out = {}
    outage = d.get("outage")
    if outage is not None:
        cause = outage.get("cause", "UNKNOWN")
        out["state"] = "SEARCHING" if cause == "NO_SCHEDULE" else cause
        out["outage_sec"] = num(outage.get("duration_ns"), 0) / 1e9 or None
    else:
        out["state"] = "CONNECTED"
        out["outage_sec"] = None

    out["lat"] = num(d.get("pop_ping_latency_ms"))
    out["drop"] = num(d.get("pop_ping_drop_rate"), 0.0)
    out["down"] = num(d.get("downlink_throughput_bps"))
    out["up"] = num(d.get("uplink_throughput_bps"))
    ob = d.get("obstruction_stats", {})
    out["obst"] = num(ob.get("fraction_obstructed"), 0.0)
    out["obst_now"] = bool(ob.get("currently_obstructed"))
    out["uptime"] = num(d.get("device_state", {}).get("uptime_s"))
    info = d.get("device_info", {})
    out["sw"] = info.get("software_version", "")
    out["hw"] = info.get("hardware_version", "")

    gps = d.get("gps_stats")
    if gps is not None:
        out["gps"] = {
            "valid": bool(gps.get("gps_valid")),
            "sats": int(num(gps.get("gps_sats"), 0)),
            "inhibit": bool(gps.get("inhibit_gps")),
        }

    rs = d.get("ready_states")
    if rs:
        out["not_ready"] = [k.upper() for k, v in rs.items() if not v]

    out["attitude"] = d.get("alignment_stats", {}).get("attitude_estimation_state")
    sus = d.get("software_update_stats", {})
    upd = sus.get("software_update_state") or d.get("software_update_state")
    if upd in SW_UPDATE:
        prog = num(sus.get("software_update_progress"))
        out["update"] = SW_UPDATE[upd] + (f" · {prog * 100:.0f}%" if prog else "")
    if d.get("swupdate_reboot_ready"):
        out["update"] = "Оновлення чекає перезавантаження"

    dis = d.get("disablement_code")
    if dis and dis != "OKAY":
        out["disabled"] = DISABLEMENT.get(dis, dis)

    first = num(d.get("seconds_to_first_nonempty_slot"))
    out["first_slot"] = first if first and first > 0 else None

    alerts = d.get("alerts", {})
    out["alerts"] = sorted(ALERT_NAMES.get(k, k) for k, v in alerts.items() if v is True)
    return out


def summary(p):
    """Готові до показу тексти та кольори — однакові для віджета і рядка меню."""
    s = {}
    name, color = STATE_NAMES.get(p["state"], (p["state"], YELLOW))
    degraded = p["state"] == "CONNECTED" and (
        p["drop"] > 0.05 or p["obst_now"] or (p["lat"] and p["lat"] > 100))
    if degraded:
        color = YELLOW
    if p.get("disabled"):
        color = RED
    s["name"], s["color"], s["degraded"] = name, color, degraded

    hint = []
    if p["state"] != "CONNECTED":
        hint.append(STATE_HINTS.get(p["state"], ""))
        if p["outage_sec"]:
            hint.append(f"Без зв'язку: {fmt_dur(p['outage_sec'])}")
        if p.get("first_slot"):
            hint.append(f"Зв'язок очікується через ~{p['first_slot']:.0f} с")
    elif degraded:
        hint.append("Нестабільне з'єднання")
    s["hint"] = [h for h in hint if h]

    g = p.get("gps")
    if not g:
        s["gps"] = ("Немає даних", GREY)
    elif g["inhibit"]:
        s["gps"] = ("Вимкнено", YELLOW)
    elif g["valid"]:
        s["gps"] = (f"Позицію визначено · {g['sats']} суп.", GREEN)
    else:
        s["gps"] = (f"Пошук · {g['sats']} суп.", BLUE)

    att = ATTITUDE.get(p.get("attitude"))
    s["att"] = att if att else ("—", GREY)

    nr = p.get("not_ready")
    if nr is None:
        s["init"] = ("—", GREY)
    elif nr:
        s["init"] = ("Запуск: " + ", ".join(nr), BLUE)
    else:
        s["init"] = ("Усі готові", GREEN)

    s["upd"] = (p["update"], BLUE) if p.get("update") else ("Актуальне", GREEN)
    return s


class Monitor:
    """Фоновий потік, що опитує антену. Інтерфейс читає snapshot() раз на секунду.
    on_event(text, important) викликається для кожної нової події (з фонового потоку)."""

    def __init__(self, on_event=None):
        self.ctx = starlink_grpc.ChannelContext(target=DISH) if starlink_grpc else None
        self.on_event = on_event
        self.lat_hist = deque(maxlen=HISTORY)
        self.log = deque(maxlen=LOG_KEEP)
        self.prev = {}
        self.data = None
        self.error = None if starlink_grpc else "Не встановлено бібліотеку"
        self.lock = threading.Lock()
        self.log_file = log_path()

    @property
    def available(self):
        return starlink_grpc is not None

    def start(self):
        if self.available:
            self._event("Монітор запущено")
            threading.Thread(target=self._loop, daemon=True).start()

    def snapshot(self):
        with self.lock:
            return self.data, self.error, list(self.lat_hist), list(self.log)

    def reboot(self):
        starlink_grpc.reboot(self.ctx)
        self._event("Надіслано команду перезавантаження")

    # ---------- журнал ----------
    def _event(self, text, important=False):
        ts = datetime.now()
        with self.lock:
            self.log.appendleft((f"{ts:%H:%M:%S}", text))
        try:
            with open(self.log_file, "a", encoding="utf-8") as f:
                f.write(f"{ts:%Y-%m-%d %H:%M:%S}  {text}\n")
        except OSError:
            pass
        if self.on_event:
            try:
                self.on_event(text, important)
            except Exception:
                pass

    def _diff(self, p):
        old = self.prev
        first = not old
        if first or old.get("reachable") is False:
            self._event("З'єднання з антеною встановлено", important=not first)
        if p["state"] != old.get("state"):
            name = STATE_NAMES.get(p["state"], (p["state"],))[0]
            # сповіщаємо, коли зв'язок зник або відновився
            imp = not first and (p["state"] == "CONNECTED" or old.get("state") == "CONNECTED")
            self._event("Стан: " + name, important=imp)
        g, og = p.get("gps"), old.get("gps")
        if g and (not og or g["valid"] != og["valid"]):
            self._event("GPS: позицію визначено" if g["valid"] else "GPS: пошук позиції")
        if p.get("attitude") != old.get("attitude") and p.get("attitude") in ATTITUDE:
            self._event("Орієнтація: " + ATTITUDE[p["attitude"]][0].lower())
        if p.get("update") != old.get("update") and p.get("update"):
            self._event(p["update"])
        if p.get("disabled") != old.get("disabled") and p.get("disabled"):
            self._event("Обмеження: " + p["disabled"], important=True)
        if p["obst_now"] and not old.get("obst_now"):
            self._event("Перешкода в полі зору антени")
        for a in set(p["alerts"]) - set(old.get("alerts", [])):
            self._event("Попередження: " + a, important=True)
        for a in set(old.get("alerts", [])) - set(p["alerts"]):
            self._event("Усунено: " + a)
        if old.get("uptime") and p.get("uptime") and p["uptime"] < old["uptime"]:
            self._event("Антену перезавантажено", important=True)
        p["reachable"] = True
        self.prev = p

    # ---------- опитування ----------
    def _loop(self):
        while True:
            try:
                raw = starlink_grpc.get_status(context=self.ctx)
                p = parse(MessageToDict(raw, preserving_proto_field_name=True))
                self._diff(p)
                with self.lock:
                    self.data, self.error = p, None
                    self.lat_hist.append(p["lat"] if p["state"] == "CONNECTED" else None)
            except Exception:
                if self.prev.get("reachable", True):
                    self._event("Втрачено з'єднання з антеною", important=bool(self.prev))
                    self.prev = {**self.prev, "reachable": False}
                with self.lock:
                    self.data, self.error = None, "Офлайн"
                    self.lat_hist.append(None)
                try:
                    self.ctx.reset_channel()
                except Exception:
                    pass
            time.sleep(POLL_SEC)
