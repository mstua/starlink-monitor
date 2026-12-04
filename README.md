# Starlink Monitor

**Starlink Monitor** is a small open-source desktop tool that shows the live status of a Starlink dish
on your local network, styled after the official Starlink app.

- **Windows** — a desktop widget (installer or portable).
- **macOS** — a menu bar item (🟢 32 ms) with full details on click, system notifications and the same desktop widget.

It shows the dish state (online, booting, searching for satellites, aligning, overheating…), download and upload
speed, latency, packet loss, obstructions, GPS, module readiness, firmware updates, account restrictions, alerts
and an event log. The interface is in Ukrainian.

📥 **Download:** [latest release](https://github.com/mstua/starlink-monitor/releases/latest)
· 🔏 [Code signing policy](CODE_SIGNING.md)
· 📄 [MIT License](LICENSE)

> Starlink Monitor is an independent project and is not affiliated with SpaceX or Starlink.

---

## Українською

Моніторинг антени Starlink у стилі застосунку Starlink:

- **Windows** — віджет на робочому столі;
- **macOS** — іконка в рядку меню (🟢 32 мс) з повною інформацією по кліку, сповіщеннями
  та віджетом на робочому столі.

Показує стан антени (онлайн, завантаження, пошук супутників, орієнтування, перегрів…),
швидкість, затримку, втрати, перешкоди, GPS, готовність модулів, оновлення ПЗ, блокування
акаунта, попередження та журнал подій.

### Завантаження

Сторінка [останнього релізу](https://github.com/mstua/starlink-monitor/releases/latest):

| Файл | Для чого |
| --- | --- |
| `Starlink-Monitor-Windows-Setup.exe` | Windows 10/11 — інсталятор (рекомендовано) |
| `Starlink-Monitor-Windows-Portable.zip` | Windows без встановлення |
| `Starlink-Monitor-macOS-Intel.dmg` | Mac з процесором Intel |
| `Starlink-Monitor-macOS-AppleSilicon.dmg` | Mac з чипом M1–M4 |

### Встановлення

**Windows:** запустіть `Starlink-Monitor-Windows-Setup.exe`. Права адміністратора не потрібні.
Інсталятор пропонує ярлик на робочому столі та автозапуск разом з Windows.

**macOS:** відкрийте `.dmg` і перетягніть **Starlink Monitor** у **Програми**. Перший запуск —
права кнопка → **Відкрити**. Дозвольте доступ до **локальної мережі**, коли macOS запитає.
Автозапуск: Системні параметри → Загальні → Об'єкти входу → **+**.

### Видалення

**Windows:** Параметри → Програми → Встановлені програми → **Starlink Monitor** → Видалити
(або «Пуск» → Starlink Monitor → **Видалити Starlink Monitor**). Портативну версію — просто видаліть теку.

**macOS:** закрийте застосунок (меню → **Вийти**) і перетягніть його з «Програм» у Кошик.
Журнал подій можна видалити з `~/Library/Logs/Starlink Monitor`.

### Важливо

- Комп'ютер має бути в мережі Starlink, антена доступна за адресою **192.168.100.1**.
- Програма звертається лише до антени у вашій локальній мережі й нікуди не передає дані.
- Журнал подій: macOS — `~/Library/Logs/Starlink Monitor/starlink_log.txt`,
  Windows — `%APPDATA%\Starlink Monitor\starlink_log.txt`.

### Code signing policy

Free code signing provided by [SignPath.io](https://about.signpath.io), certificate by [SignPath Foundation](https://signpath.org).
Докладно — у [Code signing policy](CODE_SIGNING.md).

### Збірка з вихідного коду

```
pip install -r requirements.txt
python main.py            # macOS — рядок меню, Windows — віджет
python main.py --window   # примусово віджет
```

Готові файли збираються автоматично в [GitHub Actions](.github/workflows/build.yml) після кожної зміни.
