"""check_decoder.py RUNTIME: the keyboard's decoder of RUNTIME started once as the app starts it, given one invented line of
keys, its answer compared. Run by the updater before a release is put in place, and by the installer.

Prints one line and exits 0 (ok: the keys, what they were read as, the model's load time), 1 (failed: the reading
was wrong or the decoder stopped with an error of its own), 3 (could not check: too little free memory, no GPU, as when
nobody is logged in) or 4 (not this time: the model did not load or answer within the limit, or the decoder was ended
by a signal, as macOS does when memory runs short; try again later). Reads nothing of the person's: the
decoder gets a new, empty support folder and does not record; that folder is removed at the end. At most 120 s, and
every process it started is ended."""
import json
import os
import re
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import time

# what a person types for WANT on the home row (QWERTY), as the README shows it; the decoder is sent the same keys by
# the names it knows them by (homerow.keymap.encode of WANT, from the runtime itself)
KEYS, WANT = "ghd ajkdk gflsh fls", "the quick brown fox"
LIMIT = int(os.environ.get("NAIMER_TEST_CHECK_LIMIT") or 120)   # (tests only: a shorter limit)
# as the app starts it (app/Sources/Core/Decoder.swift: ServerDecoder.bootstrap, start())
BOOTSTRAP = ("import ctypes, sys; c = ctypes.CDLL(None); getattr(c, 'setpriority', lambda *a: 0)(6, 0, 2); "
             "getattr(c, 'pthread_set_qos_class_self_np', lambda *a: 0)(0x19, 0); from homerow.server import main; "
             "main(sys.argv[1:])")
PROBE = "import mlx.core as mx; a = mx.array([1.0, 2.0]) * 2; mx.eval(a); print(mx.default_device())"
started = time.monotonic()


def left():
    return LIMIT - (time.monotonic() - started)


def end(code, line):
    print(line)
    sys.stdout.flush()
    raise SystemExit(code)


def free_bytes():
    """memory macOS can give a new process now (free, inactive, speculative and purgeable pages); None elsewhere"""
    try:
        out = subprocess.run(["/usr/bin/vm_stat"], capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    page = re.search(r"page size of (\d+) bytes", out)
    counts = dict((k.strip(), int(v)) for k, v in re.findall(r"^Pages ([a-z ]+):\s+(\d+)\.", out, re.M))
    if not page or "free" not in counts:
        return None
    return int(page.group(1)) * sum(counts.get(k, 0) for k in ("free", "inactive", "speculative", "purgeable"))


def model_bytes(rt):
    total = 0
    for root, _, files in os.walk(os.path.join(rt, "models"), followlinks=True):
        total += sum(os.path.getsize(os.path.join(root, f)) for f in files if f.endswith(".safetensors"))
    return total


def stop(p):
    if p.poll() is None:
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except OSError:
            pass
    p.wait()


def main():
    if len(sys.argv) != 2 or not os.path.isfile(os.path.join(sys.argv[1], "homerow", "server.py")):
        end(3, "could not check: usage: check_decoder.py RUNTIME (a folder with homerow/server.py)")
    rt = os.path.realpath(sys.argv[1])
    os.environ["HOMEROW_LAYOUT"] = "qwerty"      # the layout is the check's own: no file of the person's is read
    sys.path.insert(0, rt)
    try:
        from homerow.keymap import encode
        typed = encode(WANT)
    except Exception as e:
        end(1, "failed: the runtime's keymap does not load (%s)" % type(e).__name__)
    need = model_bytes(rt) * 13 // 10 + (512 << 20)
    free = free_bytes()
    if free is not None and free < need:
        end(3, "could not check: %.1f GB of memory free, the model needs about %.1f" % (free / 1e9, need / 1e9))
    support = tempfile.mkdtemp(prefix="naimer-check-")
    try:
        with open(os.path.join(support, "layout"), "w") as f:
            f.write("qwerty\n")
        env = {"HOME": os.path.expanduser("~"), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8",
               "PYTHONDONTWRITEBYTECODE": "1", "PYTHONUNBUFFERED": "1", "NAIMER_SUPPORT": support, "HOMEROW_RECORD": "0",
               # no time limit per key (settings.env's HOMEROW_SENT_LIMIT; an empty value in the environment wins and
               # means none): the keys come back to back here, and on a slower Mac what the decoder has not read within
               # the limit would be shown as the keys themselves, so the reading would depend on the Mac's speed
               "HOMEROW_SENT_LIMIT": ""}
        # the GPU first: without it (nobody logged in) the decoder fails for a reason that is not the release's
        try:
            probe = subprocess.run([sys.executable, "-c", PROBE], cwd=rt, env=env, capture_output=True, text=True,
                                   timeout=min(30, left()), start_new_session=True)
        except subprocess.TimeoutExpired:
            end(3, "could not check: the GPU did not answer within 30 s")
        if probe.returncode != 0:
            why = (probe.stderr.strip().splitlines() or ["exit %d" % probe.returncode])[-1][:200]
            if "No module named" in why:
                end(1, "failed: the Python environment is not complete (%s)" % why)
            end(3, "could not check: the GPU could not be used (%s)" % why)
        err = tempfile.TemporaryFile(mode="w+")
        p = subprocess.Popen([sys.executable, "-c", BOOTSTRAP, "--decoder", "sent"], cwd=rt, env=env,
                             stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=err, start_new_session=True)
        try:
            out = b""

            def line():
                nonlocal out
                while b"\n" not in out:
                    if left() <= 0:
                        return None
                    r, _, _ = select.select([p.stdout], [], [], min(1.0, max(0.05, left())))
                    if r:
                        chunk = os.read(p.stdout.fileno(), 65536)
                        if not chunk:
                            return ""
                        out += chunk
                first, _, out = out.partition(b"\n")
                return first.decode("utf-8", "replace")

            hello = line()
            if hello is None:
                end(4, "not this time: the model did not load within %d s" % LIMIT)
            if hello == "":
                p.wait(5)
                err.seek(0)
                tail = (err.read().strip().splitlines() or ["no message"])[-1][:200]
                if p.returncode is not None and p.returncode < 0:
                    end(4, "not this time: the decoder was ended by signal %d before it was ready" % -p.returncode)
                end(1, "failed: the decoder stopped before it was ready (exit %s: %s)" % (p.returncode, tail))
            try:
                h = json.loads(hello)
            except ValueError:
                end(1, "failed: the decoder's first line is not what the app reads")
            if not h.get("ready"):
                end(1, "failed: the decoder did not load (%s)" % h.get("error", "no reason given"))
            # parts that could not start (a list it could not read, the typist's own learning): the keyboard works
            # without them, so the release is not refused for them here; the line says which (the release's own checks
            # before it is published refuse any)
            off = ", ".join(map(str, h.get("off") or []))[:200]
            load = h.get("load_ms", 0) / 1000
            text = None
            for i in range(1, len(typed) + 1):
                q = dict(op="decode", id=i, typed=typed[:i], live=True, slips=True, exact_shift=True, context="", run=1,
                         context_app="com.apple.TextEdit")
                p.stdin.write((json.dumps(q) + "\n").encode())
                p.stdin.flush()
                while True:
                    r = line()
                    if r is None:
                        end(4, "not this time: no answer within %d s" % LIMIT)
                    if r == "":
                        rc = p.wait(5)
                        if rc < 0:
                            end(4, "not this time: the decoder was ended by signal %d while it read the keys" % -rc)
                        end(1, "failed: the decoder stopped while it was reading the keys (exit %s)" % rc)
                    try:
                        a = json.loads(r)
                    except ValueError:
                        end(1, "failed: the decoder answered with a line the app cannot read")
                    if a.get("id") == i:
                        break
                if "error" in a:
                    end(1, "failed: the decoder answered %r to the keys of %r" % (a["error"], WANT[:i]))
                text = a.get("text", "")
            if text != WANT:
                end(1, "failed: %s was read as %r, not %r" % (KEYS, text, WANT))
            end(0, "ok: %s \u2192 %s (the model loaded in %.1f s%s)" % (KEYS, text, load, "; parts that did not start: " + off if off else ""))
        finally:
            try:
                p.stdin.close()
            except OSError:
                pass
            try:
                p.wait(min(10, max(1, left())))
            except subprocess.TimeoutExpired:
                pass
            stop(p)
            err.close()
    except (OSError, ValueError) as e:
        end(3, "could not check: %s" % e)
    finally:
        shutil.rmtree(support, ignore_errors=True)


if __name__ == "__main__":
    main()
