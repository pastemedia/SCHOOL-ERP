"""Exercise the diagnostic UI with synthetic inputs. No device claims."""
from pathlib import Path
import json
import os
from playwright.sync_api import sync_playwright


def check(browser, width):
    page = browser.new_page(viewport=dict(width=width, height=800), has_touch=True)
    page.goto(Path(__file__).with_name('board.html').resolve().as_uri())
    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
    client = page.context.new_cdp_session(page)
    for brand in ('BenQ', 'MAXHUB', 'Teachmint', 'ATVI', 'Samsung'):
        page.locator('#brand').select_option(brand)
        page.locator('#model').fill('Simulation only')
        page.locator('#reset').tap()
        assert page.locator('#manual select').first.input_value() == 'Untested'
        page.locator('canvas').scroll_into_view_if_needed()
        box = page.locator('canvas').bounding_box()
        x, y = int(box['x']) + 60, int(box['y']) + 50
        fingers = [dict(x=x, y=y, id=1), dict(x=x+80, y=y, id=2)]
        for action in ('touchStart', 'touchMove', 'touchEnd'):
            client.send('Input.dispatchTouchEvent', dict(
                type=action, touchPoints=[] if action == 'touchEnd' else fingers))
            for point in fingers:
                point['y'] += 30
        for action in ('mousePressed', 'mouseReleased'):
            client.send('Input.dispatchMouseEvent', dict(
                type=action, x=x, y=y, button='left', pointerType='pen'))
        page.locator('#manual select').first.select_option('Fail')
        with page.expect_download(timeout=4000) as download:
            page.locator('.primary').press('Enter')
        report = json.loads(download.value.path().read_text())
        assert report['brand'] == brand and report['peakTouches'] == 2
        assert report['inputs'] == ['touch', 'pen']
        assert list(report['operatorChecks'].values()) == ['Fail'] + ['Untested']*7
        print(width, brand, 'simulated inputs passed')
    page.close()


with sync_playwright() as client:
    browser = client.chromium.launch(executable_path=os.getenv('OMEGA_CHROME_PATH'))
    for width in (360, 1280, 3840):
        check(browser, width)
    browser.close()
