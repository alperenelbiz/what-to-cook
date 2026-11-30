"""Device choice of scripts/install-iphone.sh, through DEVICES_LIST and --dry-run. Never builds or installs."""
import os
import subprocess
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "scripts" / "install-iphone.sh"
FILTER = Path(__file__).resolve().parent.parent / "scripts" / "wtc-console-filter.sh"

HEADER = """Name            Hostname                 Identifier                             State                Model
-------------   ----------------------   ------------------------------------   ------------------   ------------------------------
"""
UDID_A = "00008150-001A2B3C4D5E6F70"
UDID_B = "00008140-00AABBCCDDEEFF11"


def row(name, udid, state, model, reality="physical"):
    return f"{name}   {name}.coredevice.local   {udid} (UDID)   {state}   {model}   {reality}\n"


def run(tmp_path, rows, *args):
    devices = tmp_path / "devices.txt"
    devices.write_text(HEADER + "".join(rows), encoding="utf-8")
    env = {**os.environ, "DEVICES_LIST": str(devices)}
    return subprocess.run([str(SCRIPT), *args], capture_output=True, text=True, env=env)


def iphone(udid=UDID_A, state="available (paired)"):
    return row("the user iPhone", udid, state, "iPhone 17 Pro (iPhone18,1)")


SIMULATOR = row("iPhone 17 Sim", "11111111-2222-3333-4444-555555555555", "available", "iPhone 17 (iPhone18,3)", "virtual")


def test_no_device(tmp_path):
    r = run(tmp_path, [], "--dry-run")
    assert r.returncode == 1
    assert "No paired iPhone" in r.stderr


def test_simulator_only(tmp_path):
    r = run(tmp_path, [SIMULATOR], "--dry-run")
    assert r.returncode == 1
    assert "No paired iPhone" in r.stderr


def test_two_iphones(tmp_path):
    r = run(tmp_path, [iphone(UDID_A), iphone(UDID_B)], "--dry-run")
    assert r.returncode == 1
    assert "More than one paired iPhone" in r.stderr


def test_one_iphone_and_simulator_dry_run(tmp_path):
    r = run(tmp_path, [SIMULATOR, iphone()], "--dry-run")
    assert r.returncode == 0, r.stderr
    assert UDID_A in r.stdout
    assert "xcodebuild build" in r.stdout and "-scheme WhatToCook" in r.stdout
    assert "Release" in r.stdout and "-allowProvisioningUpdates" in r.stdout
    assert "devicectl device install app" in r.stdout
    assert "build/iphone/Build/Products/Release-iphoneos/WhatToCook.app" in r.stdout
    assert "process launch" not in r.stdout


def test_launch_console_prints_launch_and_filter(tmp_path):
    r = run(tmp_path, [iphone()], "--dry-run", "--launch-console")
    assert r.returncode == 0, r.stderr
    assert "com.alperenelbiz.WhatToCook" in r.stdout
    assert "process launch" in r.stdout and "wtc-console-filter.sh" in r.stdout


def test_connected_counts(tmp_path):
    r = run(tmp_path, [iphone(state="connected")], "--dry-run")
    assert r.returncode == 0, r.stderr
    assert UDID_A in r.stdout


def test_disconnected_does_not_count(tmp_path):
    r = run(tmp_path, [iphone(state="disconnected")], "--dry-run")
    assert r.returncode == 1
    assert "No paired iPhone" in r.stderr


def test_unknown_option(tmp_path):
    r = run(tmp_path, [iphone()], "--nope")
    assert r.returncode == 1


def test_console_filter_keeps_only_step_lines(tmp_path):
    log = tmp_path / "console.log"
    stream = "noise\nwtc: resume\nLaunched application with x\nsecret wtc: no\nwtc: folder-read files=3 recipes=2\n"
    r = subprocess.run([str(FILTER), str(log)], input=stream, capture_output=True, text=True)
    assert r.returncode == 0
    assert r.stdout == "wtc: resume\nLaunched application with x\nwtc: folder-read files=3 recipes=2\n"
    assert log.read_text() == stream
