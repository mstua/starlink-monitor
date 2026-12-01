"""
Starlink Monitor у рядку меню macOS.
Іконка з кольоровою точкою та затримкою вгорі екрана; клік — повна інформація.
Важливі події (зв'язок зник/відновився, попередження) — системні сповіщення macOS.
"""
import os
import subprocess
import sys

import rumps

import starlink_core as core
from starlink_core import GREEN, YELLOW, RED, BLUE, fmt_dur, fmt_mbps

DOTS = {GREEN: "🟢", YELLOW: "🟡", RED: "🔴", BLUE: "🔵", core.GREY: "⚪️"}


def noop(_):
    """Пункти з дією показуються білим, а не сірим."""


def notify(title, text):
    """Системне сповіщення macOS (через osascript — працює без підпису застосунку)."""
    t = text.replace('"', "'")
    h = title.replace('"', "'")
    try:
        subprocess.Popen(["osascript", "-e", f'display notification "{t}" with title "{h}"'],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        pass


class StarlinkBar(rumps.App):
    def __init__(self):
        super().__init__("Starlink", title="⚪️ Starlink", quit_button=None)
        self.notify_on = True
        self.show_latency = True
        self.blink = False
        self.mon = core.Monitor(on_event=self._on_event)

        I = lambda text="": rumps.MenuItem(text, callback=noop)
        self.m_state = I("Підключення…")
        self.m_hint = I("")
        self.m_down, self.m_up, self.m_lat = I(), I(), I()
        self.m_drop, self.m_obst, self.m_uptime = I(), I(), I()

        self.svc_menu = rumps.MenuItem("Службова інформація")
        self.s_gps, self.s_att, self.s_init, self.s_upd, self.s_hw = I(), I(), I(), I(), I()
        for it in (self.s_gps, self.s_att, self.s_init, self.s_upd, self.s_hw):
            self.svc_menu.add(it)

        self.alert_menu = rumps.MenuItem("Попередження")
        self.log_menu = rumps.MenuItem("Журнал подій")
        self.alert_menu.add(I("Немає"))
        self.log_menu.add(I("Порожньо"))

        self.m_notify = rumps.MenuItem("Сповіщення", callback=self._toggle_notify)
        self.m_notify.state = 1
        self.m_showlat = rumps.MenuItem("Затримка в рядку меню", callback=self._toggle_lat)
        self.m_showlat.state = 1

        self.menu = [
            self.m_state, self.m_hint, None,
            self.m_down, self.m_up, self.m_lat, self.m_drop, self.m_obst, self.m_uptime, None,
            self.svc_menu, self.alert_menu, self.log_menu, None,
            rumps.MenuItem("Показати віджет на робочому столі", callback=self._open_widget),
            rumps.MenuItem("Відкрити файл журналу", callback=self._open_log),
            self.m_notify, self.m_showlat, None,
            rumps.MenuItem("Перезавантажити антену…", callback=self._reboot),
            None,
            rumps.MenuItem("Вийти", callback=lambda _: rumps.quit_application()),
        ]
        self._last_alerts, self._last_log = None, None
        self.mon.start()
        self.timer = rumps.Timer(self._refresh, 1)
        self.timer.start()

    # ---------- події ----------
    def _on_event(self, text, important):
        if important and self.notify_on:
            notify("Starlink", text)

    # ---------- оновлення ----------
    @staticmethod
    def _fill(menu, lines, empty):
        menu.clear()
        for line in (lines or [empty]):
            menu.add(rumps.MenuItem(line, callback=noop))

    def _refresh(self, _):
        p, err, _hist, log = self.mon.snapshot()
        self.blink = not self.blink

        if err or not p:
            self.title = "🔴" + ("" if not self.show_latency else " Офлайн")
            self.m_state.title = "Стан: " + (err or "Підключення…")
            self.m_hint.title = ("Бібліотеку не знайдено" if not self.mon.available
                                 else "Немає зв'язку з антеною — перевірте живлення і мережу")
            for it, name in ((self.m_down, "Завантаження"), (self.m_up, "Вивантаження"),
                             (self.m_lat, "Затримка"), (self.m_drop, "Втрати пінгу"),
                             (self.m_obst, "Перешкоди"), (self.m_uptime, "Час роботи")):
                it.title = f"{name}: —"
            for it, name in ((self.s_gps, "GPS"), (self.s_att, "Орієнтація"),
                             (self.s_init, "Модулі"), (self.s_upd, "ПЗ"), (self.s_hw, "Модель")):
                it.title = f"{name}: —"
            alerts = []
        else:
            s = core.summary(p)
            dot = DOTS.get(s["color"], "⚪️")
            if s["color"] == BLUE and not self.blink:
                dot = "⚪️"
            if not self.show_latency:
                self.title = dot
            elif p["state"] == "CONNECTED" and p["lat"] is not None:
                self.title = f"{dot} {p['lat']:.0f} мс"
            else:
                self.title = f"{dot} {s['name']}"

            self.m_state.title = "Стан: " + s["name"]
            self.m_hint.title = " · ".join(s["hint"]) or "З'єднання стабільне"
            lat = p["lat"]
            self.m_down.title = f"Завантаження: {fmt_mbps(p['down'])} Мбіт/с"
            self.m_up.title = f"Вивантаження: {fmt_mbps(p['up'])} Мбіт/с"
            self.m_lat.title = f"Затримка: {'—' if lat is None else f'{lat:.0f}'} мс"
            self.m_drop.title = f"Втрати пінгу: {p['drop'] * 100:.1f} %"
            self.m_obst.title = f"Перешкоди: {p['obst'] * 100:.1f} %"
            self.m_uptime.title = f"Час роботи: {fmt_dur(p['uptime'])}"

            self.s_gps.title = f"{DOTS.get(s['gps'][1], '⚪️')} GPS: {s['gps'][0]}"
            self.s_att.title = f"{DOTS.get(s['att'][1], '⚪️')} Орієнтація: {s['att'][0]}"
            self.s_init.title = f"{DOTS.get(s['init'][1], '⚪️')} Модулі: {s['init'][0]}"
            self.s_upd.title = f"{DOTS.get(s['upd'][1], '⚪️')} ПЗ: {s['upd'][0]}"
            self.s_hw.title = f"Модель: {p.get('hw') or '—'}"
            alerts = ([("⛔ " + p["disabled"])] if p.get("disabled") else []) + \
                     ["⚠️ " + a for a in p["alerts"]]

        # підменю оновлюємо лише при змінах, щоб не блимало
        n = len(alerts)
        self.alert_menu.title = f"Попередження ({n})" if n else "Попередження"
        if alerts != self._last_alerts:
            self._fill(self.alert_menu, alerts, "Немає")
            self._last_alerts = alerts
        lines = [f"{t}  {m}" for t, m in log[:12]]
        if lines != self._last_log:
            self._fill(self.log_menu, lines, "Порожньо")
            self._last_log = lines

    # ---------- дії ----------
    def _toggle_notify(self, item):
        item.state = not item.state
        self.notify_on = bool(item.state)

    def _toggle_lat(self, item):
        item.state = not item.state
        self.show_latency = bool(item.state)

    def _open_widget(self, _):
        if getattr(sys, "frozen", False):
            cmd = [sys.executable, "--window"]
        else:
            cmd = [sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "main.py"),
                   "--window"]
        subprocess.Popen(cmd)

    def _open_log(self, _):
        path = self.mon.log_file
        if os.path.exists(path):
            subprocess.Popen(["open", path])
        else:
            rumps.alert("Журнал подій", f"Журнал ще порожній:\n{path}")

    def _reboot(self, _):
        if not self.mon.available:
            return
        ok = rumps.alert("Перезавантаження антени",
                         "Перезавантажити антену Starlink?\nІнтернет зникне приблизно на 1–2 хвилини.",
                         ok="Перезавантажити", cancel="Скасувати")
        if ok == 1:
            try:
                self.mon.reboot()
            except Exception as e:
                rumps.alert("Помилка", f"Не вдалося перезавантажити антену:\n{e}")


def run():
    StarlinkBar().run()


if __name__ == "__main__":
    run()
