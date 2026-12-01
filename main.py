"""
Точка входу Starlink Monitor.
  Windows                → віджет на робочому столі
  macOS                  → іконка в рядку меню (віджет відкривається з меню)
  --window               → примусово віджет
  --selftest             → перевірка збірки (використовується в GitHub Actions)
"""
import sys


def selftest():
    try:
        import starlink_grpc  # noqa: F401
        from google.protobuf.json_format import MessageToDict  # noqa: F401
        import tkinter  # noqa: F401
        import starlink_core
        import starlink_widget  # noqa: F401
        if sys.platform == "darwin":
            import rumps  # noqa: F401
            import starlink_menubar  # noqa: F401
        assert starlink_core.parse({})["state"] == "CONNECTED"
    except Exception:
        return 1
    return 0


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("-psn")]  # macOS додає -psn_…
    if "--selftest" in args:
        sys.exit(selftest())
    if "--window" in args or sys.platform != "darwin":
        from starlink_widget import run
    else:
        from starlink_menubar import run
    run()


if __name__ == "__main__":
    main()
