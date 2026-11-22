"""Build the morning report (standalone HTML) from .planning/report.json.

Usage: python tools/morning_report.py
Writes: C:/Users/dasta/OneDrive/Desktop/CLAUDE/JEUX VIDEO/Entrepreneur/Entrepreneur - rapport du matin.html
"""
import base64
import html
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = pathlib.Path(r"C:/Users/dasta/OneDrive/Desktop/CLAUDE/JEUX VIDEO/Entrepreneur/Entrepreneur - rapport du matin.html")
state = json.loads((ROOT / ".planning" / "report.json").read_text(encoding="utf-8"))

COLORS = {"fait": "#1f7a4d", "partiel": "#b26a00", "manquant": "#9a2b2b"}


def esc(s: str) -> str:
    return html.escape(str(s))


def items(lst):
    return "".join(f"<li>{esc(x)}</li>" for x in lst)


phases = "".join(
    f'<tr><td>{esc(p["name"])}</td><td><span class="b" style="background:{COLORS.get(p["status"], "#555")}">'
    f'{esc(p["status"])}</span></td><td>{esc(p["note"])}</td></tr>'
    for p in state["phases"]
)
shots = ""
for rel in state.get("screenshots", []):
    f = ROOT / rel
    if f.exists():
        data = base64.b64encode(f.read_bytes()).decode()
        shots += f'<img alt="capture" src="data:image/png;base64,{data}">'

page = f"""<!doctype html><html lang="fr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>ENTREPRENEUR — rapport du matin</title>
<style>
body{{margin:0;background:#f6f5f2;color:#1d1d1f;font:15px/1.5 system-ui,Segoe UI,sans-serif}}
main{{max-width:760px;margin:0 auto;padding:20px 16px 48px}}
h1{{font-size:24px;margin:0 0 4px}} h2{{font-size:17px;margin:28px 0 8px;border-bottom:1px solid #ddd;padding-bottom:4px}}
.sub{{color:#666;font-size:13px}} .card{{background:#fff;border-radius:10px;padding:12px 14px;box-shadow:0 1px 2px #0001}}
table{{width:100%;border-collapse:collapse;background:#fff;border-radius:10px;overflow:hidden}}
td{{padding:8px;border-bottom:1px solid #eee;vertical-align:top;font-size:14px}}
.b{{color:#fff;border-radius:6px;padding:2px 8px;font-size:12px;white-space:nowrap}}
code{{background:#eee;padding:1px 4px;border-radius:4px;font-size:13px}} img{{max-width:100%;border-radius:8px;margin:6px 0}}
.wrap{{overflow-x:auto}} ul{{padding-left:20px}}
</style></head><body><main>
<h1>ENTREPRENEUR — rapport du matin</h1>
<div class="sub">Mis à jour : {esc(state["updated"])}</div>
<h2>En bref</h2><div class="card">{esc(state["summary"])}</div>
<h2>Phases</h2><div class="wrap"><table>{phases}</table></div>
<h2>Tests</h2><div class="card">{esc(state["tests"])}</div>
<h2>Jouable aujourd'hui</h2><ul>{items(state["playable"])}</ul>
<h2>Décisions prises par défaut (nuit du 22/11)</h2><ul>{items(state["decisions"])}</ul>
<h2>Limites connues</h2><ul>{items(state["limits"])}</ul>
<h2>Captures</h2>{shots or '<div class="sub">Aucune capture.</div>'}
<h2>Lancer</h2><ul>{items(state["howto"])}</ul>
</main></body></html>"""
OUT.parent.mkdir(parents=True, exist_ok=True)
OUT.write_text(page, encoding="utf-8")
print("written", OUT)
