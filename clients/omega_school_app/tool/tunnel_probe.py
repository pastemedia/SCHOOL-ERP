"""End-to-end transport smoke test on disposable GitHub-hosted runners only."""
import hashlib
import json
import os
import pathlib
import re
import secrets
import subprocess as sp
import sys
import tempfile
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

if os.getenv('GITHUB_ACTIONS') != 'true' or os.getenv('RUNNER_ENVIRONMENT') != 'github-hosted':
    sys.exit('Requires a disposable GitHub-hosted runner')
windows = sys.platform == 'win32'
nonce = secrets.token_hex(16)
school = '1f5183d8-6088-4f52-97f6-bbb9d19a958a'
paired, resumed = threading.Event(), threading.Event()
seen = set()
url = ''


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if not self.headers.get('CF-Ray'):
            return self.send_error(403)
        auth = self.headers.get('Authorization')
        if self.path == '/ready':
            data = {'ready': True}
        elif self.path == '/api/v1/me' and auth in ('Bearer fresh', 'Bearer updated'):
            seen.add(auth)
            data = {'schoolId': school, 'userId': 'fixture', 'roles': ['Teacher']}
        else:
            return self.send_error(401)
        self.reply(data)

    def do_POST(self):
        if not self.headers.get('CF-Ray'):
            return self.send_error(403)
        body = json.loads(self.rfile.read(min(4096, int(self.headers.get('Content-Length', 0)))) or b'{}')
        if self.path == '/api/v1/pairing/redeem' and body.get('token') == nonce:
            data = dict(schoolId=school, deviceId=nonce, endpoint=url, certPinSha256='a'*64)
        elif self.path == '/api/v1/auth/login' and body.get('deviceId') == nonce and not paired.is_set():
            data = dict(accessToken='fresh', refreshToken='initial')
        elif self.path == '/api/v1/auth/refresh' and body.get('refreshToken') == 'initial' and paired.is_set():
            seen.add('refresh')
            data = dict(accessToken='updated', refreshToken='rotated')
        elif self.path == '/check/'+nonce+'/paired' and 'Bearer fresh' in seen:
            self.reply({})
            paired.set()
            return
        elif self.path == '/check/'+nonce+'/resumed' and {'Bearer updated', 'refresh'} <= seen:
            self.reply({})
            resumed.set()
            return
        else:
            return self.send_error(403)
        self.reply(data)

    def reply(self, data):
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(json.dumps(data).encode())


def run(*args):
    sp.run(args, check=True, timeout=900)


def launch(event):
    if windows:
        proc = sp.Popen(['build/windows/x64/runner/Debug/omega_school_app.exe'])
    else:
        run('adb', 'shell', 'am', 'start', '-n', 'com.omega.school.omega_school_app/.MainActivity')
    if not event.wait(120):
        raise RuntimeError('Missing client acknowledgement. Observed fixture events: '+str(seen))
    if windows:
        assert proc.wait(timeout=30) == 0


server = ThreadingHTTPServer(('127.0.0.1', 0), Fixture)
threading.Thread(target=server.serve_forever, daemon=True).start()
with tempfile.TemporaryDirectory() as tmp:
    name, digest = ('cloudflared-windows-amd64.exe','6957105acaf646bd45a85f651057bde93738a7124dc41d6324f8abfe530a7264') if windows else ('cloudflared-linux-amd64','758796d8fdea3c095a6899865e50a7a80b99d12d63a6e0e881ac14dcb1da51c2')
    exe = pathlib.Path(tmp)/name
    urllib.request.urlretrieve('https://github.com/cloudflare/cloudflared/releases/download/2026.12.2/'+name, exe)
    if hashlib.sha256(exe.read_bytes()).hexdigest() != digest:
        sys.exit('Unverified cloudflared binary')
    exe.chmod(0o700)
    log = pathlib.Path(tmp)/'tunnel.log'
    with log.open('wb') as out:
        tunnel = sp.Popen([str(exe),'tunnel','--no-autoupdate','--protocol','http2','--url',f'http://127.0.0.1:{server.server_port}'], stdout=out,stderr=out)
    try:
        for _ in range(60):
            time.sleep(2)
            match = re.search(r'https://[a-z0-9-]+\.trycloudflare\.com',log.read_text(errors='replace'))
            if match:
                url = match.group()
                try:
                    if json.load(urllib.request.urlopen(url+'/ready',timeout=5))['ready']:
                        break
                except (OSError,ValueError):
                    pass
        else:
            sys.exit('Cloudflare Quick Tunnel not ready')
        run('flutter.bat' if windows else 'flutter','build','windows' if windows else 'apk','--debug','-t','tool/reboot_probe.dart','--dart-define=PROBE_URL='+url,'--dart-define=PROBE_NONCE='+nonce)
        if not windows:
            run('adb','install','-r','build/app/outputs/flutter-apk/app-debug.apk')
        launch(paired)
        print('Paired through Cloudflare',flush=True)
        if not windows:
            def boot_id():
                return sp.check_output(['adb','shell','cat','/proc/sys/kernel/random/boot_id'],timeout=30).strip()
            before = boot_id()
            run('adb','reboot')
            time.sleep(6)
            run('adb','wait-for-device')
            for _ in range(100):
                if sp.check_output(['adb','shell','getprop','sys.boot_completed']).strip() == b'1':
                    break
                time.sleep(2)
            assert boot_id() != before
            run('adb','shell','wm','dismiss-keyguard')
        launch(resumed)
        print('Session restored through Cloudflare after '+('process restart' if windows else 'Android reboot'))
    finally:
        tunnel.terminate()
        tunnel.wait(timeout=15)
        server.shutdown()
