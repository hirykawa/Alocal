"""Run the same Japanese test prompts on two installed models, one server at a time.
Run from the repository root on macOS after building Alocal and installing both models.
"""

import http.client
import json
import socket
import statistics
import subprocess
import tempfile
import threading
import time
from pathlib import Path

models = Path.home() / "Library/Application Support/Alocal"

tasks = [
    (
        "説明",
        "日本で新幹線を初めて利用する旅行者へ、乗車前から降車までの流れを日本語で5項目に分けて説明してください。",
    ),
    (
        "敬語",
        "自然なビジネス敬語へ書き換えて。依頼と自分の行動を区別し、原文にない内容を加えない。変換文のみ。\nまだ発注しないで。私が明日15時までに確認して連絡するね。",
    ),
    (
        "議事録",
        "次の文字起こしから決定、作業、未決を1行ずつ抽出。推測禁止。\n林：公開は水曜の案でしたが、金曜に決定です。森：私が木曜までに資料を直します。林：予算は未定です。",
    ),
    (
        "計算",
        "1冊850円の本を4冊、合計から15%割引し、その後送料280円を加える。合計金額を数字のみで返して。",
    ),
    (
        "論理",
        "赤、青、緑、白の箱を一列に置いた。白は青のすぐ右、緑は赤のすぐ左。青は赤より左。左から順に色名4文字だけ答えて。",
    ),
    (
        "JSON",
        "次の文から担当、期限、件数をキー名とし、件数は整数でJSONだけ返す。\n小林が4月8日までに見積書を12件作成する。",
    ),
    (
        "条件",
        "会議は40分。全員が参加できる最も早い開始時刻をHH:MMだけで答えて。Aは9:00〜11:00、Bは9:20〜10:30、Cは9:45〜12:00に空いている。",
    ),
    (
        "訂正",
        "次の連絡から最終的な集合日時と場所だけを書いて。\n当初の予定は5月8日9時に東口。場所は西口に変更。開始を1時間遅らせます。日にちはそのままです。",
    ),
]


class Client(http.client.HTTPConnection):
    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(300)
        self.sock.connect(sock)


def query(data):
    c = Client("localhost")
    c.request(
        "POST",
        "/v1/chat/completions",
        json.dumps(data),
        {"Content-Type": "application/json"},
    )
    r = c.getresponse()
    if r.status != 200:
        raise Exception(r.read())
    return r


for name in ["LFM", "Loyal"]:
    with tempfile.TemporaryDirectory(dir="/tmp") as t:
        sock = t + "/m.sock"
        loyal = name == "Loyal"
        args = (
            [
                "--cpu-moe",
                "--no-repack",
                "--fit",
                "off",
                "--no-warmup",
                "-ub",
                "128",
                "-b",
                "512",
            ]
            if loyal
            else []
        )
        path = models / (
            "Pack-of-Pups-0fd0bfd5-Q4-v1.gguf" if loyal else "LFM3-1.7B-QAD-Q4_0.gguf"
        )
        if not path.is_file():
            raise FileNotFoundError(path)
        server = subprocess.Popen(
            [
                ".build/Alocal.app/Contents/MacOS/llama-server",
                "-m",
                path,
                "-ngl",
                "99",
                "--host",
                sock,
                "-np",
                "1",
                "-c",
                "32768" if loyal else "65536",
                "--cache-ram",
                "0",
                "--jinja",
                "--no-ui",
                "--reasoning",
                "on",
                "--no-reasoning-preserve",
                "--reasoning-budget",
                "1024",
                "--repeat-penalty",
                "1.1",
            ]
            + args,
            stdout=subprocess.DEVNULL,
            stderr=open(".build/" + name + ".log", "w"),
        )
        rss = []
        stop = threading.Event()

        def monitor():
            while not stop.wait(0.25):
                val = subprocess.run(
                    ["ps", "-o", "rss=", "-p", str(server.pid)], capture_output=True
                ).stdout.strip()
                if val:
                    rss.append(int(val) * 1024 / 1e9)

        try:
            start = time.monotonic()
            while server.poll() == None:
                try:
                    c = Client("localhost")
                    c.request("GET", "/health")
                    if c.getresponse().status == 200:
                        break
                except OSError:
                    pass
                time.sleep(0.12)
            if server.poll() != None:
                raise RuntimeError("Server failed to start")
            print(name, "load", round(time.monotonic() - start, 2), flush=True)
            thread = threading.Thread(target=monitor, daemon=True)
            thread.start()
            latency = []
            speeds = []
            for label, prompt in tasks:
                start = time.monotonic()
                r = query(
                    {
                        "messages": [dict(role="user", content=prompt)],
                        "temperature": 0,
                        "stream": True,
                        "chat_template_kwargs": {"enable_thinking": False},
                        "max_tokens": 120,
                    }
                )
                ans = ""
                first = None
                perf = None
                for line in r:
                    if not line.startswith(b"data: ") or b"[DONE]" in line:
                        continue
                    obj = json.loads(line[6:])
                    if obj.get("timings"):
                        perf = obj["timings"]
                    if obj["choices"]:
                        ans += obj["choices"][0]["delta"].get("content") or ""
                        if ans and not first:
                            first = time.monotonic() - start
                if not perf:
                    raise RuntimeError("No timings")
                dt = time.monotonic() - start
                latency.append(first or dt)
                if perf["predicted_n"] > 5:
                    speeds.append(perf["predicted_per_second"])
                print(
                    name,
                    label,
                    round(first or dt, 3),
                    round(dt, 2),
                    perf["predicted_n"],
                    round(perf["predicted_per_second"], 2),
                    repr(ans),
                    flush=True,
                )
            print(
                name,
                "median first",
                statistics.median(latency),
                "median tok/s (n>5)",
                statistics.median(speeds),
                "peak rss GB",
                max(rss),
                flush=True,
            )
        finally:
            stop.set()
            server.terminate()
            server.wait(timeout=10)
