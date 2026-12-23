#!/usr/bin/env python3
"""Run opt-in, real Skydive speech and input checks on a paired iPhone."""
import argparse
import json
import re
import subprocess
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True,
                          timeout=30).stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true", required=True,
                        help="Share screen and microphone with OpenAI and play sample prompts")
    parser.add_argument("device", help="iPhone identifier from xcrun devicectl list devices")
    parser.add_argument("scenario", choices=["bilingual", "clipboard", "replacement"])
    args = parser.parse_args()
    config = (ROOT / "Config/Local.xcconfig").read_text()
    app = re.search(r"(?m)^PROBE_BUNDLE_ID\s*=\s*([\w.-]+)", config)[1]
    pad = app + ".TypingPad"
    device = ["--device", args.device, "--timeout", "15"]

    def launch(bundle, *flags, fresh=False):
        run("xcrun", "devicectl", "device", "process", "launch", *device,
            *(["--terminate-existing"] if fresh else []), bundle, *flags)

    def read(bundle, filename):
        with tempfile.TemporaryDirectory() as directory:
            dest = Path(directory) / filename
            run("xcrun", "devicectl", "device", "copy", "from", *device,
                "--domain-type", "appDataContainer", "--domain-identifier", bundle,
                "--source", "Library/Caches/" + filename, "--destination", str(dest))
            return json.loads(dest.read_text())

    def state():
        return read(app, "live-typing.json")

    def result():
        return read(pad, "result91.json")

    def check():
        live = state()
        if not (live["streaming"] and live["outside"] and live["stage"] == "running"):
            raise RuntimeError("Test session no longer active")

    def step(prompt, expected, voice="Samantha", timeout=28):
        check()
        with tempfile.TemporaryDirectory() as directory:
            sample = str(Path(directory) / "prompt.aiff")
            run("say", "-v", voice, "-r", "158", "-o", sample, prompt)
            run("afplay", "-v", "0.55", sample)
        deadline = time.monotonic() + timeout
        value = {}
        while time.monotonic() < deadline:
            time.sleep(2)
            value = result()
            if expected(value):
                time.sleep(2)
                if expected(result()):
                    print("Passed", prompt, flush=True)
                    return
        raise RuntimeError(f"Unconfirmed prompt {prompt!r}, test counters {value}, {state()}")

    if "passcodeRequired: false" not in run("xcrun", "devicectl", "device", "info",
                                            "lockState", *device):
        raise RuntimeError("Unlock the paired iPhone first")
    try:
        launch(app, "--live-typing", fresh=True)
        time.sleep(7)
        for _ in range(6):
            if state()["streaming"]:
                break
            time.sleep(2)
        else:
            raise RuntimeError("Live test did not start")
        launch(pad, fresh=True)
        time.sleep(3)
        empty = result()
        if empty["aLength"] or empty["bLength"] or empty["focus"] != 1:
            raise RuntimeError("Expected two empty fields")
        if args.scenario == "clipboard":
            phrase = "the blue bird flies above the quiet green valley."
            step("Enter the following sentence into the first field. " + phrase,
                 lambda r: r["a"] == phrase and r["aLength"] == len(phrase))
            step("Select all in the first field. Use Copy. Then paste the selection "
                 "into the second field. Do not retype it.",
                 lambda r: r["a"] == phrase and r["same"] and r["copies"] > 0 and r["selectedAll"], timeout=40)
        elif args.scenario == "replacement":
            step("בשדה הראשון כתוב שלום עולם", lambda r: r["a"] == "שלום עולם", "Carmit")
            step("Select all in the first field and replace it with the word hello.",
                 lambda r: r["a"] == "hello" and r["aLength"] == 5 and r["selectedAll"])
        else:
            step("Type the word blue in the first field.", lambda r: r["a"] == "blue")
            time.sleep(8)
            step("Append a space and the word river.", lambda r: r["a"] == "blue river")
            step("Delete only the last letter.", lambda r: r["a"] == "blue rive")
            step("בשדה השני כתוב שלום עולם",
                 lambda r: r["a"] == "blue rive" and r["b"] == "שלום עולם", "Carmit")
        check()
        print(state())
    finally:
        try:
            launch(app)
            time.sleep(2)
            if state()["stage"] != "ended":
                launch(app, fresh=True)
        except Exception:
            launch(app, fresh=True)
            raise


if __name__ == "__main__":
    main()
