import datetime as dt
import json
import pathlib
import re
import subprocess
import time
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape

APP = "com.im7ames.periodify"
OUT = pathlib.Path("screenshots")
OUT.mkdir(exist_ok=True)

def adb(*args, stdin=None):
    return subprocess.check_output(["adb", *args], input=stdin, timeout=45)

def shell(*args):
    return adb("shell", *args)

def ui():
    for _ in range(3):
        shell("uiautomator", "dump", "/sdcard/periodify-qa.xml")
        try:
            return ET.fromstring(adb("exec-out", "cat", "/sdcard/periodify-qa.xml"))
        except (ET.ParseError, subprocess.CalledProcessError):
            time.sleep(1)
    raise RuntimeError("Could not read the watch UI")

def tap(text):
    for node in ui().iter("node"):
        if node.get("text") != text:
            continue
        x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds")))
        shell("input", "tap", str((x1+x2)//2), str((y1+y2)//2))
        time.sleep(1)
        return
    raise AssertionError(f"Missing {text}")

def shot(name):
    image = adb("exec-out", "screencap", "-p")
    if not image.startswith(b"\x89PNG"):
        raise AssertionError("Screenshot is not a PNG")
    (OUT / f"{name}.png").write_bytes(image)

adb("install", "-r", "build/wear/outputs/apk/debug/wear-debug.apk")
shell("svc", "power", "stayon", "true")
shell("input", "keyevent", "KEYCODE_WAKEUP")
shell("wm", "dismiss-keyguard")
shell("am", "force-stop", APP)
now = dt.datetime.strptime(shell("date '+%Y-%m-%d %H:%M'").decode().strip(), "%Y-%m-%d %H:%M")
day = now.date().isoformat()
bells = {}
lessons = []
for index, (subject, room, color) in enumerate([
    ("Science", "Lab 2", "#70B8D9"), ("Maths", "M12", "#F49B3F"),
    ("English", "E06", "#AE6DF9"), ("History", "H19", "#DA91FE"),
]):
    period = f"P{index+1}"
    start = now + dt.timedelta(minutes=(index-1)*50-12)
    end = start + dt.timedelta(minutes=45)
    midnight = now.replace(hour=0, minute=0)
    last_minute = now.replace(hour=23, minute=59)
    start = min(max(start, midnight), last_minute - dt.timedelta(minutes=1))
    end = min(max(end, start + dt.timedelta(minutes=1)), last_minute)
    bells[period] = f"{start:%H:%M}-{end:%H:%M}"
    lessons.append(dict(date=day, subject=subject, period=period, room=room, color=color))
homework = [
    {"title":"Read chapter 4","subject":"English","teacher":"Ms Taylor","set":now.strftime("%d/%m/%Y"),
     "due":(now+dt.timedelta(days=2)).strftime("%d/%m/%Y"),"status":"Not Due","completed":"false"},
    {"title":"Practise fractions","subject":"Maths","teacher":"Mr James","set":now.strftime("%d/%m/%Y"),
     "due":(now+dt.timedelta(days=3)).strftime("%d/%m/%Y"),"status":"Not Due","completed":"true"},
]
data = dict(schema=1, scrapedAt=day+"T08:00:00Z", bells=bells, lessons=lessons, homework=homework)
preferences = f'<map><string name="snapshot">{escape(json.dumps(data))}</string></map>'
adb("shell", f"run-as {APP} sh -c 'mkdir -p shared_prefs && cat > shared_prefs/periodify.xml'", stdin=preferences.encode())
shell("am", "start", "-W", "-n", f"{APP}/.WatchActivity")
time.sleep(2)
shot("wear-timetable")
tap("Homework")
shot("wear-homework-list")
tap("Read chapter 4")
assert any("Taylor" in node.get("text", "") for node in ui().iter("node"))
shot("wear-homework-detail")
for name, flag in [("wear-complication-lessons", "false"), ("wear-complication-homework", "true")]:
    shell("am", "start", "-W", "-n", f"{APP}/.ComplicationPreviewActivity", "--ez", "homework", flag)
    time.sleep(1)
    shot(name)
