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

def wait_for(text, attempts=20):
    for _ in range(attempts):
        screen = ui()
        if any(node.get("text") == text for node in screen.iter("node")):
            return
        time.sleep(3)
    ET.ElementTree(screen).write(OUT / "wear-failed-ui.xml")
    raise AssertionError(f"Timed out waiting for {text}")

def shot(name):
    image = adb("exec-out", "screencap", "-p")
    if not image.startswith(b"\x89PNG"):
        raise AssertionError("Screenshot is not a PNG")
    (OUT / f"{name}.png").write_bytes(image)

adb("install", "-r", "build/wear/outputs/apk/debug/wear-debug.apk")
shell("svc", "power", "stayon", "true")
shell("input", "keyevent", "KEYCODE_WAKEUP")
shell("wm", "dismiss-keyguard")
time.sleep(35)
shell("input", "keyevent", "KEYCODE_HOME")
time.sleep(5)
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
wait_for("Homework")
shot("wear-timetable")
tap("Homework")
wait_for("Read chapter 4")
shot("wear-homework-list")
tap("Read chapter 4")
assert any("Taylor" in node.get("text", "") for node in ui().iter("node"))
shot("wear-homework-detail")
for name, flag in [("wear-complication-lessons", "false"), ("wear-complication-homework", "true")]:
    shell("am", "start", "-W", "-n", f"{APP}/.ComplicationPreviewActivity", "--ez", "homework", flag)
    time.sleep(1)
    shot(name)

def relative_input(kind, *fraction):
    raw = shell("wm", "size").decode()
    width, height = map(int, re.findall(r"(\d+)x(\d+)", raw)[-1])
    values = [str(round(value * [width, height][i % 2])) for i, value in enumerate(fraction)]
    if kind == "swipe":
        values.append("650" if values[:2] == values[2:] else "360")
    shell("input", kind, *values)
    time.sleep(1)

def open_carousel():
    shell("input", "keyevent", "KEYCODE_HOME")
    time.sleep(1)
    relative_input("swipe", .82, .50, .19, .50)

def page_nodes():
    return list(ui().iter("node"))

def find(nodes, description):
    return next((node for node in nodes if description in (node.get("content-desc"), node.get("text"))), None)

def tap_node(node):
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds")))
    shell("input", "tap", str((x1+x2)//2), str((y1+y2)//2))
    time.sleep(1)

def scan_carousel():
    for _ in range(8):
        nodes = page_nodes()
        if any(re.match(r"Today, page \d+ of \d+", n.get("content-desc", ""))
               or re.match(r"Today · \d+/\d+", n.get("text", "")) for n in nodes):
            return nodes
        relative_input("swipe", .82, .50, .19, .50)
    return None

open_carousel()
nodes = scan_carousel()
if nodes is None:
    open_carousel()
    relative_input("swipe", .50, .12, .50, .12)
    relative_input("tap", .50, .89)
    for _ in range(12):
        nodes = page_nodes()
        target = next((n for n in nodes if any(re.search(r"Today.s timetable", n.get(k, ""))
                      for k in ("text", "content-desc"))), None)
        if target is not None:
            tap_node(target)
            break
        relative_input("swipe", .50, .82, .50, .25)
    shell("input", "keyevent", "KEYCODE_BACK")
    open_carousel()
    nodes = scan_carousel()
if nodes is None:
    ET.ElementTree(ui()).write(OUT / "wear-tile-failed-ui.xml")
    raise AssertionError("Could not locate the timetable in the Wear OS carousel")
while previous := find(nodes, "Previous lessons"):
    tap_node(previous)
    nodes = page_nodes()
seen = set()
for index in range(1, 9):
    seen.update(n.get("text") for n in nodes)
    shot(f"wear-tile-page-{index}")
    following = find(nodes, "Next lessons")
    if following is None:
        break
    tap_node(following)
    nodes = page_nodes()
assert {row["subject"] for row in lessons} <= seen, seen
