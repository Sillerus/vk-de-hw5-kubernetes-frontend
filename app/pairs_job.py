import argparse
import csv
import gzip
import hashlib
import io
import json
import os
import resource
import socket
import statistics
import sys
import time
from itertools import combinations
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "hw3"))
from common import BUCKET, RAW_KEY, s3_client
from mapreduce import map_records, read_chunk_lines

HW3_SHA256 = "f073918f0709a7cb407b6899d3e147bebc09b1aa0e5d61d9a2a25bb05da71ed0"
RUN = os.environ.get("RUN", "default")
T0 = time.time()

def log(msg):
    print(f"{time.strftime('%H:%M:%S')} [{socket.gethostname()}] {msg}", flush=True)

def cgroup_peak():
    for p in ("/sys/fs/cgroup/memory/memory.max_usage_in_bytes", "/sys/fs/cgroup/memory.peak"):
        try:
            return int(Path(p).read_text()) / 2**20, Path(p).name
        except (OSError, ValueError):
            pass
    return float("nan"), "нет данных"

def cgroup_peak_mib():
    return cgroup_peak()[0]

def cgroup_usage_mib():
    for p in ("/sys/fs/cgroup/memory/memory.usage_in_bytes", "/sys/fs/cgroup/memory.current"):
        try:
            return int(Path(p).read_text()) / 2**20
        except (OSError, ValueError):
            pass
    return float("nan")

def cgroup_limit_mib():
    for p in ("/sys/fs/cgroup/memory/memory.limit_in_bytes", "/sys/fs/cgroup/memory.max"):
        try:
            v = Path(p).read_text().strip()
            return float("inf") if v == "max" or int(v) > 2**60 else int(v) / 2**20
        except (OSError, ValueError):
            pass
    return float("nan")

def report_memory():
    peak, name = cgroup_peak()
    log(f"пик памяти: cgroup {name} = {peak:.1f} МиБ, "
        f"ru_maxrss = {resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024:.1f} МиБ, "
        f"предел cgroup = {cgroup_limit_mib():.0f} МиБ, время {time.time() - T0:.1f} с")

def count_pairs(s3, start, end, size, acc):
    data, nbytes = read_chunk_lines(s3, start, end, size)
    records, stats = map_records(data, start == 0)
    del data
    for _area, skills, sal in records:
        for pair in combinations(skills, 2):
            v = acc.setdefault(pair, [0, []])
            v[0] += 1
            if sal is not None:
                v[1].append(sal)
    return stats, nbytes

def pairs_csv(acc):
    rows = sorted(((k, c, s) for k, (c, s) in acc.items()), key=lambda r: (-r[1], r[0]))
    buf = io.StringIO()
    w = csv.writer(buf, lineterminator="\n")
    w.writerow(["skill1", "skill2", "vacancies", "n_salary", "median_salary"])
    for (a, b), c, s in rows:
        w.writerow([a, b, c, len(s), f"{statistics.median(s):.2f}" if s else ""])
    return buf.getvalue().encode(), rows

def finish(s3, acc, key):
    data, rows = pairs_csv(acc)
    sha = hashlib.sha256(data).hexdigest()
    s3.put_object(Bucket=BUCKET, Key=key, Body=data)
    occ = sum(r[1] for r in rows)
    log(f"итог: уникальных пар {len(rows)}, вхождений {occ}, файл s3://{BUCKET}/{key}")
    ref = list(csv.DictReader(open(HERE / "ref" / "hw3_top10_pairs.csv", encoding="utf-8")))
    log("топ-10 пар навыков (ДЗ 5)                    | ДЗ 3")
    ok = True
    for i, ((a, b), c, s) in enumerate(rows[:10]):
        r = ref[i]
        same = (a, b, c) == (r["skill1"], r["skill2"], int(r["vacancies"]))
        ok &= same
        log(f"{i + 1:2d}. {a + ' + ' + b:28s} {c:5d}  | {r['skill1']} + {r['skill2']} {r['vacancies']}  "
            f"{'совпадает' if same else 'НЕ СОВПАДАЕТ'}")
    log(f"топ-10 {'СОВПАЛ' if ok else 'НЕ СОВПАЛ'} с ДЗ 3; sha256 k2_pairs.csv {sha[:16]}..., "
        f"ДЗ 3 {HW3_SHA256[:16]}... -> {'файл пар совпадает с ДЗ 3 целиком' if sha == HW3_SHA256 else 'файл отличается'}")
    return ok

def single(args):
    s3 = s3_client()
    size = s3.head_object(Bucket=BUCKET, Key=RAW_KEY)["ContentLength"]
    step = int(args.chunk_mb * 2**20)
    log(f"режим single: s3://{BUCKET}/{RAW_KEY} ({size} байт), части по {args.chunk_mb:g} МиБ, "
        f"предел памяти контейнера {cgroup_limit_mib():.0f} МиБ")
    acc, lines, variant = {}, 0, 0
    for i, st in enumerate(range(0, size, step)):
        stats, _ = count_pairs(s3, st, min(st + step, size), size, acc)
        lines += stats["lines"]
        variant += stats["variant"]
        log(f"часть {i}: строк {stats['lines']}, вакансий варианта {stats['variant']}, "
            f"память cgroup сейчас {cgroup_usage_mib():.0f} МиБ, "
            f"пик {cgroup_peak_mib():.0f} МиБ")
    log(f"строк {lines}, вакансий варианта {variant}")
    finish(s3, acc, f"hw5/{RUN}/k2_pairs.csv")
    report_memory()

def map_part(args):
    s3 = s3_client()
    idx = int(os.environ.get("JOB_COMPLETION_INDEX", args.index))
    size = s3.head_object(Bucket=BUCKET, Key=RAW_KEY)["ContentLength"]
    start, end = size * idx // args.chunks, size * (idx + 1) // args.chunks
    log(f"режим map: часть {idx} из {args.chunks}, байты [{start}, {end})")
    acc = {}
    stats, nbytes = count_pairs(s3, start, end, size, acc)
    body = gzip.compress("\n".join(json.dumps([a, b, c, s], ensure_ascii=False)
                                   for (a, b), (c, s) in acc.items()).encode(), 1)
    s3.put_object(Bucket=BUCKET, Key=f"hw5/{RUN}/partials/part-{idx:03d}.jsonl.gz", Body=body)
    log(f"часть {idx} готова: строк {stats['lines']}, вакансий варианта {stats['variant']}, "
        f"пар {len(acc)}, прочитано {nbytes} байт")
    report_memory()

def reduce_parts(args):
    s3 = s3_client()
    acc = {}
    for idx in range(args.chunks):
        obj = s3.get_object(Bucket=BUCKET, Key=f"hw5/{RUN}/partials/part-{idx:03d}.jsonl.gz")
        for line in filter(None, gzip.decompress(obj["Body"].read()).decode().split("\n")):
            a, b, c, s = json.loads(line)
            v = acc.setdefault((a, b), [0, []])
            v[0] += c
            v[1].extend(s)
    log(f"режим reduce: собрано {args.chunks} частей из s3://{BUCKET}/hw5/{RUN}/partials/")
    ok = finish(s3, acc, f"hw5/{RUN}/k2_pairs.csv")
    report_memory()
    sys.exit(0 if ok else 1)

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["single", "map", "reduce"])
    ap.add_argument("--chunk-mb", type=float, default=float(os.environ.get("CHUNK_MB", "256")))
    ap.add_argument("--chunks", type=int, default=int(os.environ.get("CHUNKS", "8")))
    ap.add_argument("--index", type=int, default=0)
    a = ap.parse_args()
    {"single": single, "map": map_part, "reduce": reduce_parts}[a.mode](a)
