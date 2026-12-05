"""Offline release-floor checks using a disposable repository."""
import importlib.util
import subprocess
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location('build_floor', root / 'macos/package/build-floor.py')
floor = importlib.util.module_from_spec(spec)
spec.loader.exec_module(floor)


def rejects(fn, error):
    try:
        fn()
    except error:
        return
    raise AssertionError('expected rejection')


with tempfile.TemporaryDirectory() as tmp:
    def git(*args):
        subprocess.run(['git', '-C', tmp, *args], check=True, capture_output=True)
    git('init', '-q')
    git('config', 'user.email', 'test@example.invalid')
    git('config', 'user.name', 'Test')
    path = Path(tmp) / 'macos'
    path.mkdir()
    (path / 'build.sh').write_text('<key>CFBundleVersion</key><string>5</string>\n')
    git('add', '.')
    git('commit', '-qm', 'baseline')
    rejects(lambda: floor.check(tmp, 6), subprocess.CalledProcessError)
    git('tag', 'v1.0.0')
    floor.check(tmp, 6)
    rejects(lambda: floor.check(tmp, 5), ValueError)
    rejects(lambda: floor.check(tmp, 6, 7), ValueError)
    (path / 'version.env').write_text('SUBMARINE_BUILD=8\n')
    git('add', '.')
    git('commit', '-qm', 'new release')
    git('tag', 'v1.0.1')
    rejects(lambda: floor.check(tmp, 8), ValueError)
    floor.check(tmp, 9, 7)
    (path / 'version.env').write_text('SUBMARINE_BUILD=bad\n')
    (path / 'build.sh').write_text('missing\n')
    git('add', '.')
    git('commit', '-qm', 'missing metadata')
    git('tag', 'v1.0.2')
    rejects(lambda: floor.check(tmp, 10), ValueError)
print('PASS: tagged, missing, stale and explicit build floors')

# Exercise production baseline selection without network or production keys.
import json
from unittest.mock import patch
import xml.etree.ElementTree as ET
spec = importlib.util.spec_from_file_location('appcast', root / 'macos/package/appcast.py')
appcast = importlib.util.module_from_spec(spec)
spec.loader.exec_module(appcast)
class Signer:
    def verify_feed(self, path):
        return ET.parse(path).getroot()

def download(url, path):
    if url.endswith('/releases/latest'):
        path.write_text(json.dumps({'tag_name': 'v1.0.0', 'draft': False, 'prerelease': False,
            'assets': [{'name': n} for n in ('Submarine-v1.0.0-macos-universal.zip', 'Submarine-v1.0.0-macos-universal.dmg')]}))
    else:
        path.write_text('<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item><sparkle:version>9</sparkle:version></item></channel></rss>')
with patch.object(appcast, 'https_download', download):
    assert appcast.production_previous(Signer(), True) == 5
    previous = appcast.production_previous(Signer(), False)
    assert previous == 9
    rejects(lambda: appcast.require_newer(9, previous), ValueError)
    appcast.require_newer(10, previous)
with patch.object(appcast, 'https_download', side_effect=OSError('offline')):
    rejects(lambda: appcast.production_previous(Signer(), False), OSError)
print('PASS: production baseline selection, stale candidate and offline failure')
