import functools, http.server, os, plistlib, shutil, subprocess, threading, time

S = os.path.dirname(os.path.abspath(__file__))
DEV = os.environ["SPIKE_SIGN_IDENTITY"]  # security find-identity -v -p codesigning
ENT = f"{S}/otaspike/macos/Runner/Release.entitlements"
FW = "Contents/Frameworks/App.framework"
RUN = f"{S}/runs{os.getpid()}"


def sh(*args):
    r = subprocess.run(args, capture_output=True, text=True)
    if r.returncode:
        print("CMD FAILED", args[:3], r.stderr.strip()[-300:])
    return r


def sign(path, ident, *extra):
    sh("codesign", "--force", "--timestamp=none", "--sign", ident, *extra, path)


def make_patch(name, ident, tamper=False):
    root = f"{RUN}/serve/{name}"
    shutil.copytree(f"{S}/patched.app/{FW}", f"{root}/fw", symlinks=True)
    sign(f"{root}/fw", ident)
    a = f"{root}/fw/Versions/A"
    if tamper:
        with open(f"{a}/App", "r+b") as f:
            f.seek(os.path.getsize(f"{a}/App") // 2)
            f.write(b"\xde\xad\xbe\xef" * 64)
    os.rename(a, f"{root}/A")
    with open(f"{root}/files.txt", "w") as out:
        for d, _, files in os.walk(f"{root}/A"):
            for n in files:
                out.write(os.path.relpath(f"{d}/{n}", f"{root}/A") + "\n")


def make_app(name, ident, hardened):
    app = f"{RUN}/{name}.app"
    shutil.copytree(f"{S}/loader.app", app, symlinks=True)
    with open(f"{app}/Contents/Info.plist", "rb") as f:
        info = plistlib.load(f)
    info["CFBundleIdentifier"] = f"com.example.otaspike.{name}{os.getpid()}"
    with open(f"{app}/Contents/Info.plist", "wb") as f:
        plistlib.dump(info, f)
    opts = ["--options", "runtime"] if hardened else []
    for n in sorted(os.listdir(f"{app}/Contents/Frameworks")):
        sign(f"{app}/Contents/Frameworks/{n}", ident, *opts)
    sign(app, ident, "--entitlements", ENT, *opts)
    d = sh("codesign", "-dv", app).stderr
    print(f"\n##### app={name}", [l for l in d.splitlines() if "flags" in l or "Team" in l])
    return app


def launch(app, label, fetch=None):
    env = dict(os.environ)
    env.pop("SPIKE_FETCH", None)
    if fetch:
        env["SPIKE_FETCH"] = f"http://127.0.0.1:{PORT}/{fetch}"
    p = subprocess.Popen([f"{app}/Contents/MacOS/otaspike"], env=env,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    start, seen = time.time(), []
    def read():
        for raw in p.stdout:
            seen.append((time.time() - start, raw.decode(errors="replace").rstrip()))
    reader = threading.Thread(target=read, daemon=True)
    reader.start()
    loaded = ""
    try:
        p.wait(timeout=25)
    except subprocess.TimeoutExpired:
        lsof = subprocess.run(["lsof", "-p", str(p.pid), "-Fn"], capture_output=True, text=True).stdout
        loaded = [l[1:] for l in lsof.splitlines() if l.endswith("App.framework/Versions/A/App")]
        p.kill()
    p.wait()
    reader.join(timeout=3)
    keep = [f"{t:5.1f}s {l}" for t, l in seen
            if any(k in l for k in ("SPIKE", "MARKER", "rror", "dlopen", "ignature"))]
    state = "still running" if p.returncode == -9 else f"exited {p.returncode}"
    print(f"--- {label}: {state}")
    for l in keep[:12]:
        print("   ", l[:400])
    for l in loaded or []:
        print("    mapped:", "PATCH" if "/Library/" in l else "BUNDLED", l[-80:])


os.makedirs(f"{RUN}/serve")
make_patch("adhoc", "-")
make_patch("team", DEV)
make_patch("tampered", DEV, tamper=True)

class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a):
        pass


handler = functools.partial(Quiet, directory=f"{RUN}/serve")
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
PORT = srv.server_address[1]
# files are listed relative to A/, served at <name>/A/<rel>
threading.Thread(target=srv.serve_forever, daemon=True).start()

a = make_app("adhoc", "-", hardened=False)
launch(a, "no patch")
launch(a, "fetch ad-hoc patch", "adhoc")
launch(a, "relaunch, patch on disk")
print("    app signature intact:", sh("codesign", "--verify", "--deep", "--strict", a).returncode == 0)

h = make_app("hardened", DEV, hardened=True)
launch(h, "no patch")
launch(h, "same-team patch", "team")
launch(h, "relaunch, patch on disk")
launch(h, "ad-hoc patch", "adhoc")
launch(h, "tampered patch", "tampered")
print("    app signature intact:", sh("codesign", "--verify", "--deep", "--strict", h).returncode == 0)
srv.shutdown()
