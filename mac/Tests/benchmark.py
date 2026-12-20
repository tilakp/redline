"""Measure the release CLI on the audit cases. Time includes startup and JSON."""
import json
import statistics
import subprocess
import tempfile
import time
from pathlib import Path

binary = Path(__file__).resolve().parents[1] / "Redline.app/Contents/MacOS/Redline"
with tempfile.TemporaryDirectory() as directory:
    source = Path(directory) / "input.json"
    output = Path(directory) / "result.json"
    for count in (1000, 1499, 1500, 1501, 2000):
        before = "\n\n".join(f"Paragraph {i} opens Monday with a short update." for i in range(count))
        source.write_text(json.dumps([[before, before.replace("Monday", "Friday")]]))
        times = []
        for _ in range(4):
            start = time.monotonic()
            subprocess.run([binary, "--diff", source, output], check=True)
            times.append((time.monotonic() - start) * 1000)
        changes = sum("del" in s for s in json.loads(output.read_text())[0]["segs"])
        print(f"{count} paragraphs, {changes} changes, {statistics.median(times):.1f} ms")
        assert changes == count
