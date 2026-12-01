"""
Віджет Starlink Monitor у стилі застосунку Starlink (Windows і macOS).
Перетягування — лівою кнопкою миші, меню — кнопка ≡ або права кнопка миші.
"""
import os
import subprocess
import sys
import tkinter as tk
import tkinter.font as tkfont
from tkinter import messagebox

import starlink_core as core
from starlink_core import GREEN, YELLOW, RED, BLUE, fmt_dur, fmt_mbps

MAC = sys.platform == "darwin"

BLACK = "#000000"
CARD = "#141416"
CARD_BORDER = "#2a2a2e"
WHITE = "#ffffff"
MUTED = "#8e8e93"
FAINT = "#4a4a50"
RED_BG = "#1b0d0e"
W = 300
R = 16
LOG_LINES = 6


def pick_font(root):
    fams = set(tkfont.families(root))
    for f in ("D-DIN", "DIN Alternate", "Bahnschrift", "SF Pro Display",
              "Helvetica Neue", "Segoe UI", "Helvetica"):
        if f in fams:
            return f
    return "TkDefaultFont"


class Card(tk.Canvas):
    """Темна картка зі скругленими кутами; вміст кладеться у self.body."""

    def __init__(self, parent, bg=CARD, border=CARD_BORDER, pad=14):
        super().__init__(parent, bg=BLACK, highlightthickness=0, width=W - 24, height=20)
        self.fill, self.border, self.pad = bg, border, pad
        self.body = tk.Frame(self, bg=bg)
        self.create_window(pad, pad, window=self.body, anchor="nw", width=W - 24 - 2 * pad)
        self.body.bind("<Configure>", self._redraw)

    def _redraw(self, e):
        w, h = W - 24, e.height + 2 * self.pad
        self.config(height=h)
        self.delete("bg")
        x1, y1, x2, y2, r = 1, 1, w - 1, h - 1, R
        pts = [x1 + r, y1, x2 - r, y1, x2, y1, x2, y1 + r, x2, y2 - r, x2, y2,
               x2 - r, y2, x1 + r, y2, x1, y2, x1, y2 - r, x1, y1 + r, x1, y1]
        self.create_polygon(pts, smooth=True, fill=self.fill, outline=self.border,
                            width=1, tags="bg")
        self.tag_lower("bg")


class Widget:
    def __init__(self, root):
        self.root = root
        self.F = pick_font(root)
        self.mon = core.Monitor()
        self.blink = False
        self.topmost = tk.BooleanVar(value=True)
        self.show_log = tk.BooleanVar(value=True)
        self.show_svc = tk.BooleanVar(value=True)

        root.title("Starlink Monitor")
        root.configure(bg=BLACK)
        root.overrideredirect(True)
        root.attributes("-topmost", True)
        root.geometry("+40+60")
        self._build()
        self.mon.start()
        self._refresh_ui()

    def font(self, size, bold=False):
        if MAC:                      # на macOS шрифти Tk виглядають дрібнішими
            size = round(size * 1.3)
        return (self.F, size, "bold" if bold else "normal")

    # ---------- побудова інтерфейсу ----------
    def _build(self):
        root, F = self.root, self.font

        head = tk.Frame(root, bg=BLACK)
        head.pack(fill="x", padx=12, pady=(12, 0))
        self.burger = tk.Canvas(head, width=40, height=40, bg=BLACK, highlightthickness=0,
                                cursor="hand2")
        self.burger.create_oval(1, 1, 39, 39, fill="#1c1c1e", outline="#2c2c2e")
        for y in (16, 24):
            self.burger.create_line(12, y, 28, y, fill=WHITE, width=2)
        self.burger.pack(side="left")
        self.burger.bind("<Button-1>", self._menu)
        tit = tk.Frame(head, bg=BLACK)
        tit.pack(side="left", padx=10)
        tk.Label(tit, text="Starlink", fg=WHITE, bg=BLACK, font=F(15, True)).pack(anchor="w")
        self.dev_lbl = tk.Label(tit, text="Антена", fg=MUTED, bg=BLACK, font=F(8))
        self.dev_lbl.pack(anchor="w")

        st = tk.Frame(root, bg=BLACK)
        st.pack(fill="x", padx=16, pady=(18, 0))
        self.dot = tk.Canvas(st, width=16, height=16, bg=BLACK, highlightthickness=0)
        self.dot_id = self.dot.create_oval(2, 2, 14, 14, fill=FAINT, outline="")
        self.dot.pack(side="left", pady=(4, 0))
        self.state_lbl = tk.Label(st, text="Підключення", fg=WHITE, bg=BLACK, font=F(22, True))
        self.state_lbl.pack(side="left", padx=(8, 4))
        tk.Label(st, text="›", fg=MUTED, bg=BLACK, font=F(18)).pack(side="left", pady=(2, 0))
        self.hint_lbl = tk.Label(root, text="", fg=MUTED, bg=BLACK, font=F(9), justify="left",
                                 anchor="w", wraplength=W - 32)
        self.hint_lbl.pack(fill="x", padx=16, pady=(2, 10))

        # червона картка попереджень
        self.alert_slot = tk.Frame(root, bg=BLACK)
        self.alert_slot.pack(fill="x", padx=12)
        self.alert_card = Card(self.alert_slot, bg=RED_BG, border=RED)
        ab = self.alert_card.body
        row = tk.Frame(ab, bg=RED_BG)
        row.pack(fill="x")
        ic = tk.Canvas(row, width=24, height=24, bg=RED_BG, highlightthickness=0)
        ic.create_oval(2, 2, 22, 22, outline=WHITE, width=1.5)
        ic.create_text(12, 12, text="!", fill=WHITE, font=F(10, True))
        ic.pack(side="left", anchor="n", pady=(2, 0))
        self.alert_title = tk.Label(row, text="", fg=WHITE, bg=RED_BG, font=F(11, True),
                                    justify="left", anchor="w", wraplength=W - 90)
        self.alert_title.pack(side="left", padx=(10, 0), fill="x")
        self.alert_body = tk.Label(ab, text="", fg=MUTED, bg=RED_BG, font=F(9),
                                   justify="left", anchor="w", wraplength=W - 60)
        self.alert_body.pack(fill="x", pady=(6, 0))

        # статистика
        stats = Card(root)
        stats.pack(padx=12, pady=(8, 0))
        sb = stats.body
        self._section(sb, "Статистика")
        grid = tk.Frame(sb, bg=CARD)
        grid.pack(fill="x", pady=(6, 0))
        self.vals = {}
        tiles = [("down", "Завантаження", "Мбіт/с"), ("up", "Вивантаження", "Мбіт/с"),
                 ("lat", "Затримка", "мс"), ("drop", "Втрати", "%"),
                 ("obst", "Перешкоди", "%"), ("uptime", "Час роботи", "")]
        for i, (key, name, unit) in enumerate(tiles):
            cell = tk.Frame(grid, bg=CARD)
            cell.grid(row=i // 3, column=i % 3, sticky="w", pady=4)
            vr = tk.Frame(cell, bg=CARD)
            vr.pack(anchor="w")
            v = tk.Label(vr, text="—", fg=WHITE, bg=CARD,
                         font=F(15 if key != "uptime" else 11, True))
            v.pack(side="left", anchor="s")
            if unit:
                tk.Label(vr, text=unit, fg=MUTED, bg=CARD, font=F(8)).pack(
                    side="left", anchor="s", padx=(2, 0), pady=(0, 3))
            tk.Label(cell, text=name, fg=MUTED, bg=CARD, font=F(8)).pack(anchor="w")
            self.vals[key] = v
        for c in range(3):
            grid.columnconfigure(c, weight=1, uniform="t")
        self.chart = tk.Canvas(sb, width=W - 52, height=44, bg=CARD, highlightthickness=0)
        self.chart.pack(pady=(10, 0))

        # службова інформація
        self.svc_card = Card(root)
        self.svc_card.pack(padx=12, pady=(8, 0))
        vb = self.svc_card.body
        self._section(vb, "Службова інформація")
        self.svc = {}
        for key, name in [("gps", "GPS"), ("att", "Орієнтація"), ("init", "Готовність модулів"),
                          ("upd", "Програмне забезпечення")]:
            r = tk.Frame(vb, bg=CARD)
            r.pack(fill="x", pady=(6, 0))
            tk.Label(r, text=name, fg=MUTED, bg=CARD, font=F(9)).pack(side="left")
            v = tk.Label(r, text="—", fg=WHITE, bg=CARD, font=F(9, True), anchor="e",
                         justify="right", wraplength=140)
            v.pack(side="right")
            d = tk.Canvas(r, width=8, height=8, bg=CARD, highlightthickness=0)
            d.create_oval(0, 0, 8, 8, fill=FAINT, outline="", tags="d")
            d.pack(side="right", padx=(0, 6))
            self.svc[key] = (v, d)

        # журнал подій
        self.log_card = Card(root)
        self.log_card.pack(padx=12, pady=(8, 12))
        lb = self.log_card.body
        self._section(lb, "Журнал подій")
        self.log_rows = []
        for _ in range(LOG_LINES):
            r = tk.Frame(lb, bg=CARD)
            r.pack(fill="x", pady=(4, 0))
            t = tk.Label(r, text="", fg=FAINT, bg=CARD, font=F(8), width=8, anchor="w")
            t.pack(side="left")
            m = tk.Label(r, text="", fg=WHITE, bg=CARD, font=F(9), anchor="w", justify="left",
                         wraplength=W - 120)
            m.pack(side="left", fill="x")
            self.log_rows.append((t, m))

        self.menu = tk.Menu(root, tearoff=0, bg="#1c1c1e", fg=WHITE, activebackground="#2c2c2e",
                            activeforeground=WHITE, font=F(10), bd=0)
        self.menu.add_checkbutton(label="Поверх усіх вікон", variable=self.topmost,
                                  command=lambda: root.attributes("-topmost", self.topmost.get()))
        self.menu.add_checkbutton(label="Службова інформація", variable=self.show_svc,
                                  command=self._toggle_cards)
        self.menu.add_checkbutton(label="Журнал подій", variable=self.show_log,
                                  command=self._toggle_cards)
        self.menu.add_command(label="Відкрити файл журналу", command=self._open_log)
        self.menu.add_separator()
        self.menu.add_command(label="Перезавантажити антену…", command=self._reboot)
        self.menu.add_separator()
        self.menu.add_command(label="Закрити віджет", command=root.destroy)

        self._bind_drag(root)

    def _section(self, parent, text):
        tk.Label(parent, text=text, fg=WHITE, bg=parent["bg"], font=self.font(11, True),
                 anchor="w").pack(fill="x")

    def _bind_drag(self, w):
        if w is not self.burger:
            w.bind("<ButtonPress-1>", self._drag_start, add="+")
            w.bind("<B1-Motion>", self._drag_move, add="+")
            w.bind("<Button-3>", self._menu, add="+")
            w.bind("<Button-2>", self._menu, add="+")   # права кнопка на macOS
        for ch in w.winfo_children():
            self._bind_drag(ch)

    # ---------- оновлення ----------
    def _set_svc(self, key, pair):
        text, color = pair
        v, d = self.svc[key]
        v.config(text=text)
        d.itemconfig("d", fill=color)

    def _show_alert(self, title, body):
        if title:
            self.alert_title.config(text=title)
            self.alert_body.config(text=body)
            if not self.alert_card.winfo_ismapped():
                self.alert_card.pack()
        elif self.alert_card.winfo_ismapped():
            self.alert_card.pack_forget()

    def _refresh_ui(self):
        p, err, hist, log = self.mon.snapshot()
        self.blink = not self.blink

        if err or not p:
            self.dot.itemconfig(self.dot_id, fill=RED)
            self.state_lbl.config(text=err or "Підключення")
            if not self.mon.available:
                hint = "Бібліотеку starlink-grpc-core не знайдено"
            else:
                hint = ("Немає зв'язку з антеною. Перевірте живлення, кабель "
                        "і що комп'ютер підключено до мережі Starlink.")
            self.hint_lbl.config(text=hint)
            for v in self.vals.values():
                v.config(text="—", fg=WHITE)
            for k in self.svc:
                self._set_svc(k, ("—", FAINT))
            self._show_alert("", "")
        else:
            s = core.summary(p)
            color = s["color"]
            self.dot.itemconfig(self.dot_id, fill=color if (color != BLUE or self.blink) else FAINT)
            self.state_lbl.config(text=s["name"])
            self.hint_lbl.config(text="\n".join(s["hint"]))
            self.dev_lbl.config(text=p.get("hw") or "Антена")

            lat = p["lat"]
            self.vals["lat"].config(text="—" if lat is None else f"{lat:.0f}",
                                    fg=YELLOW if lat and lat > 100 else WHITE)
            d = p["drop"]
            self.vals["drop"].config(text=f"{d * 100:.1f}",
                                     fg=RED if d > 0.2 else YELLOW if d > 0.05 else WHITE)
            self.vals["down"].config(text=fmt_mbps(p["down"]))
            self.vals["up"].config(text=fmt_mbps(p["up"]))
            self.vals["obst"].config(text=f"{p['obst'] * 100:.1f}",
                                     fg=YELLOW if p["obst"] > 0.01 else WHITE)
            self.vals["uptime"].config(text=fmt_dur(p["uptime"]))
            for k in ("gps", "att", "init", "upd"):
                self._set_svc(k, s[k])

            if p.get("disabled"):
                self._show_alert(p["disabled"],
                                 "Сервіс обмежено. Перевірте акаунт у застосунку Starlink.")
            elif p["alerts"]:
                first, rest = p["alerts"][0], p["alerts"][1:]
                self._show_alert(first, "\n".join(rest) if rest else "Антена повідомляє про проблему.")
            else:
                self._show_alert("", "")

        for i, (t, m) in enumerate(self.log_rows):
            t.config(text=log[i][0] if i < len(log) else "")
            m.config(text=log[i][1] if i < len(log) else "")

        self._draw_chart(hist)
        self.root.after(1000, self._refresh_ui)

    def _draw_chart(self, hist):
        c = self.chart
        c.delete("all")
        w, h, top_pad = W - 52, 44, 14
        pts = [x for x in hist if x is not None]
        top = max(max(pts), 80) if pts else 80
        c.create_text(0, 0, text="Затримка · 3 хв", anchor="nw", fill=MUTED, font=self.font(8))
        c.create_text(w, 0, text=f"{top:.0f} мс", anchor="ne", fill=FAINT, font=self.font(8))
        c.create_line(0, h - 1, w, h - 1, fill=CARD_BORDER)
        step = w / max(core.HISTORY - 1, 1)
        offset = core.HISTORY - len(hist)
        prev = None
        for i, v in enumerate(hist):
            x = (i + offset) * step
            if v is None:
                c.create_line(x, top_pad, x, h - 1, fill="#3a1416", width=2)
                prev = None
                continue
            y = h - 2 - (v / top) * (h - top_pad - 4)
            if prev:
                c.create_line(prev[0], prev[1], x, y, fill=WHITE, width=1.5)
            prev = (x, y)
        if prev:
            c.create_oval(prev[0] - 3, prev[1] - 3, prev[0] + 3, prev[1] + 3, fill=GREEN, outline="")

    # ---------- дрібниці ----------
    def _toggle_cards(self):
        self.svc_card.pack_forget()
        self.log_card.pack_forget()
        if self.show_svc.get():
            self.svc_card.pack(padx=12, pady=(8, 0 if self.show_log.get() else 12))
        if self.show_log.get():
            self.log_card.pack(padx=12, pady=(8, 12))

    def _open_log(self):
        path = self.mon.log_file
        if not os.path.exists(path):
            messagebox.showinfo("Starlink", f"Журнал ще порожній:\n{path}")
        elif hasattr(os, "startfile"):
            os.startfile(path)
        elif MAC:
            subprocess.Popen(["open", path])

    def _drag_start(self, e):
        self._dx, self._dy = e.x_root - self.root.winfo_x(), e.y_root - self.root.winfo_y()

    def _drag_move(self, e):
        self.root.geometry(f"+{e.x_root - self._dx}+{e.y_root - self._dy}")

    def _menu(self, e):
        self.menu.tk_popup(e.x_root, e.y_root)

    def _reboot(self):
        if not self.mon.available:
            return
        if messagebox.askyesno("Перезавантаження антени",
                               "Перезавантажити антену Starlink?\n\n"
                               "Інтернет зникне приблизно на 1–2 хвилини."):
            try:
                self.mon.reboot()
            except Exception as e:
                messagebox.showerror("Помилка", f"Не вдалося перезавантажити антену:\n{e}")


def run():
    root = tk.Tk()
    Widget(root)
    root.mainloop()


if __name__ == "__main__":
    run()
