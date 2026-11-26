import asyncio
import html
import re
from pathlib import Path

from playwright.async_api import async_playwright

HERE = Path(__file__).parent
LOGS = HERE.parent / "logs"
IMG = HERE / "img"
MARK = [r"OOMKilled", r"Guaranteed", r"СОВПАЛ с ДЗ 3", r"совпадает", r"SHA-256 совпадает", r"Insufficient cpu",
        r"Preempted by pod[^\n]*", r"Killing", r"exceeded quota[^\n]*", r"must specify[^\n]*",
        r"Completed Indexes:\s+\S+", r"пик по cgroup[^\n]*", r"memory\.peak = [0-9.]+ МиБ",
        r"Pending", r"preemptionPolicy=Never", r"\bReady\b", r"заявка заданий шага 3 = [0-9]+m"]

def read(p):
    return (LOGS / p).read_text(encoding="utf-8")

def between(text, start, end=None):
    i = text.index(start)
    j = text.index(end, i + len(start)) if end else len(text)
    return text[i:j].rstrip()

def cut(text, width=200):
    text = re.sub("[\U0001F000-\U0001FFFF\u23f3\ufe0f]", "", text)
    return "\n".join(l if len(l) <= width else l[:width - 3] + "..." for l in text.splitlines())

def render(text):
    out = html.escape(text)
    for m in MARK:
        out = re.sub(m, lambda x: f"<b>{x.group(0)}</b>", out)
    out = re.sub(r"^(\[[\d:]+\] \$ .*)$", r"<span class=cmd>\1</span>", out, flags=re.M)
    return out

PAGE = """<!doctype html><html><head><meta charset=utf-8><style>
body{margin:0;background:#d9dce1;padding:18px;font-family:'DejaVu Sans Mono',monospace}
.win{width:1400px;border-radius:8px;overflow:hidden;box-shadow:0 6px 24px rgba(0,0,0,.25)}
.bar{background:#3b3f46;color:#cfd3da;font:13px 'DejaVu Sans',sans-serif;padding:7px 12px;display:flex;gap:7px;align-items:center}
.dot{width:12px;height:12px;border-radius:50%;display:inline-block}
pre{margin:0;background:#1e2127;color:#d7dae0;font-size:12px;line-height:1.42;padding:12px 14px;white-space:pre-wrap;word-break:break-all}
b{color:#7ee787;font-weight:bold} .cmd{color:#79c0ff}
</style></head><body><div class=win><div class=bar><span class=dot style="background:#ff5f57"></span>
<span class=dot style="background:#febc2e"></span><span class=dot style="background:#28c840"></span>
&nbsp;TITLE</div><pre>BODY</pre></div></body></html>"""

c0, c1, s1, s2, s3 = (read(f) for f in ["00_cluster.txt", "01_images.txt", "10_step1_memory.txt",
                                         "20_step2_s3_parallel.txt", "30_step3_scheduling.txt"])
SHOTS = {
    "s1_cluster": ("hw5-toolbox: /work/repo - кластер kind в Docker Desktop и образы", c0.strip() + "\n\n" + c1.strip()),
    "s2_oom": ("hw5-toolbox: /work/repo - шаг 1.1: предел 256 МиБ", between(s1, "=== 1.1", "=== 1.2")),
    "s3_measure": ("hw5-toolbox: /work/repo - шаг 1.2: замер пика памяти", between(s1, "=== 1.2", "=== 1.3")),
    "s4_tuned": ("hw5-toolbox: /work/repo - шаги 1.3-1.4: ниже пика и подобранный предел", between(s1, "=== 1.3")),
    "s5_rustfs": ("hw5-toolbox: /work/repo - шаг 2: RustFS в кластере и перенос данных", between(s2, "=== 2.1", "=== 2.3")),
    "s6_map": ("hw5-toolbox: /work/repo - шаг 2.3: Indexed Job по частям файла",
               between(s2, "=== 2.3", "] $ cat $REPO/logs/20_map_watch.txt").rsplit("\n[", 1)[0]),
    "s7_reduce": ("hw5-toolbox: /work/repo - шаг 2.4: сведение частей и сверка с ДЗ 3", between(s2, "=== 2.4")),
    "s8_cpu": ("hw5-toolbox: /work/repo - шаг 3.1: ожидание при нехватке CPU", between(s3, "=== 3.0", "] $ podevents hw5 \"cpu").rsplit("\n[", 1)[0]),
    "s9_preempt": ("hw5-toolbox: /work/repo - шаг 3.2: вытеснение по приоритету", between(s3, "=== 3.2", "] $ kubectl get pods -n hw5 -l \"job in (batch-low,urgent-high)\" -o custom-columns=POD:.metadata.name,CLASS").rsplit("\n[", 1)[0]),
    "s10_quota": ("hw5-toolbox: /work/repo - шаг 3.3: квота пространства имён", between(s3, "=== 3.3", "] $ kubectl get pods -n hw5-quota -o custom").rsplit("\n[", 1)[0]),
}

async def main():
    async with async_playwright() as p:
        b = await p.chromium.launch(executable_path="/opt/pw-browsers/chromium-1243/chrome-linux64/chrome")
        pg = await b.new_page(viewport={"width": 1436, "height": 400}, device_scale_factor=2)
        for name, (title, text) in SHOTS.items():
            await pg.set_content(PAGE.replace("TITLE", html.escape(title)).replace("BODY", render(cut(text))))
            await (await pg.query_selector(".win")).screenshot(path=str(IMG / f"{name}.png"))
            print(name)
        await b.close()

asyncio.run(main())
