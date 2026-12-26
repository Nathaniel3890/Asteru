"""Apply the fork name to upstream ARB translations before Flutter codegen."""
from pathlib import Path
import re

directory = Path(__file__).resolve().parents[1] / "assets" / "translations"
for path in directory.glob("app_*.arb"):
    source = path.read_text(encoding="utf-8")
    text = source.replace("Dartotsu", "Asteru")
    if path.name == "app_en.arb":
        text = re.sub(r'("dcConnectDesc":\s*)".*?",\s*$', r'\1"Discord asks for permission to update your presence. You may see the original app name on Discord’s authorization page. Asteru saves only the refresh token.",', text, flags=re.M)
    if text != source:
        path.write_text(text, encoding="utf-8")
