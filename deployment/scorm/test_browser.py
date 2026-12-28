"""Run with Playwright Chromium, optionally set OMEGA_CHROME_PATH."""
import functools
import http.server
import json
import os
from pathlib import Path
import tempfile
import threading
from playwright.sync_api import sync_playwright
from prepare import prepare

MANIFEST = """<manifest xmlns="urn:school" xmlns:adl="urn:adl">
<organizations><organization><item identifierref="x" parameters="?unit=1">
<title>Reading</title><adl:dataFromLMS>chapter</adl:dataFromLMS>
</item></organization></organizations><resources>
<resource identifier="x" href="lesson.html?a=b#test"/></resources></manifest>"""

LESSON = """<body><script>
const legacy=LEGACY;
const api=legacy?parent.API:parent.API_1484_11;
function call(name,...args){return api[(legacy?"LMS":"")+name](...args)}
function check(value){if(!value)throw Error("Course assertion failed")}
check(location.search==="?a=b&unit=1");
check(call("Initialize","")==="true");
check(call("GetValue","cmi.launch_data")==="chapter");
const entry=call("GetValue",legacy?"cmi.core.entry":"cmi.entry");
const score=legacy?"cmi.core.score.raw":"cmi.score.raw";
if (entry==="resume") {
  check(call("GetValue",score)==="81");
  check(call("GetValue","cmi.suspend_data")==="bookmark");
  if(!legacy)check(call("GetValue","cmi.interactions.0.correct_responses.0.pattern")==="A");
} else {
  check(call("SetValue",score,"81")==="true");
  check(call("SetValue","cmi.suspend_data","bookmark")==="true");
  check(call("SetValue","cmi.interactions.0.id","q1")==="true");
  check(call("SetValue","cmi.interactions.0.type","choice")==="true");
  check(call("SetValue","cmi.interactions.0.correct_responses.0.pattern","A")==="true");
}
check(call("Commit","")==="true");
check((legacy?api.LMSFinish(""):api.Terminate(""))==="true");
document.body.textContent=entry;
</script>"""


def exercise(browser, root, legacy):
    src = root / 'src'
    src.mkdir()
    out = root / 'prepared'
    (src / 'imsmanifest.xml').write_text(MANIFEST)
    (src / 'lesson.html').write_text(LESSON.replace("LEGACY", json.dumps(legacy)))
    assert prepare(src, out) == 1
    key, = json.loads((out / 'activities.json').read_text())
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(out))
    with http.server.ThreadingHTTPServer(('127.0.0.1', 0), handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        url = f'http://127.0.0.1:{server.server_port}/player.html#{key}'
        for width in (360, 1280):
            page = browser.new_page(viewport={'width': width, 'height': 730})
            page.goto(url)
            assert page.frames[1].locator('body').inner_text() == 'ab-initio'
            page.reload()
            assert page.frames[1].locator('body').inner_text() == 'resume'
            page.locator('#copy').click()
            assert '81' in page.locator('#report').input_value()
            with page.expect_download() as download:
                page.locator('#download').click()
            exported = root / 'export.json'
            download.value.save_as(exported)
            data = json.loads(exported.read_text())
            assert data['data']['raw'] == '81'
            other = browser.new_page(viewport={'width': width, 'height': 730})
            other.goto(url)
            assert other.frames[1].locator('body').inner_text() == 'ab-initio'
            other.on('dialog', lambda dialog: dialog.accept())
            with other.expect_navigation():
                other.locator('#file').set_input_files(exported)
            assert other.frames[1].locator('body').inner_text() == 'resume'
            data['data']['writes'].append(['cmi.__proto__.polluted', 'yes'])
            other.locator('#file').set_input_files(dict(
                name='bad.json', mimeType='application/json', buffer=json.dumps(data).encode()))
            other.get_by_text('Import failed', exact=False).wait_for(timeout=3000)
            assert other.evaluate('({}).polluted') is None
            page.close()
            other.close()
            print('1.2' if legacy else '2004', width, 'passed')
        server.shutdown()


def sequence(browser, root):
    src = root / 'src'
    src.mkdir()
    out = root / 'prepared'
    (src / 'imsmanifest.xml').write_text("""<manifest xmlns="urn:school" xmlns:s="urn:seq">
    <organizations><organization identifier="course"><title>Two lessons</title>
    <item identifier="one" identifierref="first"><title>First</title></item>
    <item identifier="two" identifierref="last"><title>Last</title></item>
    <s:sequencing><s:controlMode flow="true"/></s:sequencing>
    </organization></organizations><resources>
    <resource identifier="first" href="a.html"/><resource identifier="last" href="b.html"/>
    </resources></manifest>""")
    (src / 'a.html').write_text("""<button onclick='go()'>Continue</button><script>
        const api=parent.API_1484_11;api.Initialize("");
        function go(){api.SetValue("adl.nav.request","continue");api.Terminate("")}
        </script>""")
    (src / 'b.html').write_text("""<body><script>
        document.body.textContent=parent.API_1484_11.Initialize("");
        </script>""")
    assert prepare(src, out) == 2
    first, last = json.loads((out / 'activities.json').read_text())
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(out))
    with http.server.ThreadingHTTPServer(('127.0.0.1', 0), handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        page = browser.new_page()
        page.on('pageerror', lambda e: print(str(e)[:200]))
        page.goto(f'http://127.0.0.1:{server.server_port}/player.html#{first}')
        page.frames[1].locator('button').click()
        page.frame_locator('iframe').get_by_text('true').wait_for(timeout=4000)
        assert page.url.endswith(last)
        print('2004 flow passed')
        page.close()
        server.shutdown()


if __name__ == '__main__':
    with sync_playwright() as client:
        browser = client.chromium.launch(executable_path=os.getenv('OMEGA_CHROME_PATH'))
        with tempfile.TemporaryDirectory() as root:
            sequence(browser, Path(root))
        for legacy in (True, False):
            with tempfile.TemporaryDirectory() as root:
                exercise(browser, Path(root), legacy)
        browser.close()
