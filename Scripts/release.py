"""Plan one monotonically versioned release and generate its AltSource."""
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import zipfile

from prepare import ROOT, IDENTIFIER, MOTION, curl

DIST = ROOT / 'dist'
BASE = json.loads((ROOT / 'Scripts/version.json').read_text())
REPO = 'hmantis38/Playdrop'
WEB = 'https://github.com/' + REPO
SOURCE = WEB + '/releases/latest/download/source.json'
APP = 'Payload/Playdrop.app/'


def numbers(value):
    if not re.fullmatch(r'[0-9]+(?:\.[0-9]+){1,3}', value):
        raise ValueError('Expected a stable numeric version')
    return tuple(map(int, value.split('.')))


def wheel(package, data):
    version = data['info']['version']
    numbers(version)
    filename = package.replace('-', '_') + '-' + version + '-py3-none-any.whl'
    entry = next(f for f in data['urls'] if f['filename'] == filename and not f.get('yanked'))
    digest = entry['digests']['sha256']
    if not re.fullmatch('[0-9a-f]{64}', digest):
        raise ValueError('Malformed wheel digest')
    return [package, version, digest]


def stable_packages():
    def metadata(package, version=''):
        path = DIST / (package + '.json')
        curl('https://pypi.org/pypi/' + package + '/' + version + 'json', path)
        return json.loads(path.read_text())
    info = metadata('yt-dlp')
    specs = info['info']['requires_dist']
    versions = {m.group(1) for spec in specs if (m := re.match(
        r'^yt[-_]dlp[-_]ejs\s*==\s*([\d.]+)\s*(?:;|$)', spec, re.I))}
    if len(versions) != 1:
        raise ValueError('Review the changed yt-dlp JavaScript dependency before publishing')
    ejs = versions.pop()
    numbers(ejs)
    return [wheel('yt-dlp', info), wheel('yt-dlp-ejs', metadata('yt-dlp-ejs', ejs + '/')), BASE['packages'][2]]


def plan(previous, packages, commit):
    latest = previous[0] if previous else None
    engine = packages[0][1]
    floor = max(numbers(BASE['packages'][0][1]), numbers(latest['engine']) if latest else ())
    if numbers(engine) < floor:
        raise ValueError('Refusing a yt-dlp downgrade')
    version, build, notes = BASE['version'], BASE['build'], BASE['notes']
    if latest:
        changed = latest['commit'] != commit
        if not changed and numbers(engine) == numbers(latest['engine']):
            return None
        if numbers(version) <= numbers(latest['version']):
            major, minor, patch = numbers(latest['version'])
            version = f'{major}.{minor}.{patch + 1}'
            notes = 'Playdrop app update.' if changed else 'Automatic downloader update.'
            if changed and os.environ.get('PLAYDROP_NOTES'):
                notes = os.environ['PLAYDROP_NOTES'].strip()[:800]
        build = str(max(int(build), int(latest['buildVersion']) + 1))
    return dict(version=version, build=build, notes=notes + ' Includes yt-dlp ' + engine + '.',
                packages=packages, commit=commit, previous=previous)


def previous_versions():
    releases = json.loads(subprocess.check_output(['gh', 'api', f'repos/{REPO}/releases?per_page=20']))
    if not any(not item['draft'] and not item['prerelease'] for item in releases):
        return []
    old = DIST / 'previous.json'
    curl(SOURCE, old)
    app = json.loads(old.read_text())['apps'][0]
    if app['bundleIdentifier'] != IDENTIFIER or not app['versions']:
        raise ValueError('Invalid existing source')
    return app['versions']


def feed(config, ipa):
    with zipfile.ZipFile(ipa) as z:
        info = plistlib.loads(z.read(APP + 'Info.plist'))
        assert info['CFBundleIdentifier'] == IDENTIFIER
        assert info['CFBundleShortVersionString'] == config['version']
        assert info['CFBundleVersion'] == config['build']
        assert info['EngineVersion'] == config['packages'][0][1]
        assert info['AppRevision'] == config['commit']
        assert info['NSMotionUsageDescription'] == MOTION
        for name, ver, _ in config['packages']:
            assert APP + 'python/lib/python3.13/site-packages/' + name.replace('-', '_') + '-' + ver + '.dist-info/METADATA' in z.namelist()
    icon = WEB + '/releases/download/v' + config['version'] + '/Playdrop.png'
    release = dict(version=config['version'], buildVersion=config['build'], date=datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
                   localizedDescription=config['notes'], engine=info['EngineVersion'], commit=config['commit'],
                   wheels=[dict(name=n, version=v, sha256=h) for n, v, h in config['packages'][:2]],
                   downloadURL=WEB + '/releases/download/v' + config['version'] + '/Playdrop.ipa',
                   size=ipa.stat().st_size, sha256=hashlib.sha256(ipa.read_bytes()).hexdigest(), minOSVersion=info['MinimumOSVersion'])
    app = dict(name='Playdrop', bundleIdentifier=IDENTIFIER, developerName='hmantis38',
               subtitle='Your offline video library', iconURL=icon, tintColor='FA354A',
               localizedDescription='Organize your own videos in folders, preview frames while seeking and watch offline. Playdrop updates include yt-dlp.',
               appPermissions=dict(entitlements=[], privacy={'NSMotionUsageDescription': MOTION}),
               versions=[release] + config['previous'], screenshotURLs=[])
    return dict(name='Playdrop', identifier=IDENTIFIER + '.source', sourceURL=SOURCE, iconURL=icon,
                website=WEB, subtitle='Playdrop and yt-dlp for iPhone', tintColor='FA354A', apps=[app], news=[])


def main():
    DIST.mkdir(exist_ok=True)
    dest = DIST / 'plan.json'
    if sys.argv[1] == 'plan':
        config = plan(previous_versions(), stable_packages(), os.environ['GITHUB_SHA'])
        if 'GITHUB_OUTPUT' in os.environ:
            with open(os.environ['GITHUB_OUTPUT'], 'a') as out:
                print('publish=' + ('yes' if config else 'no'), file=out)
        if config:
            dest.write_text(json.dumps(config, indent=2))
            print('Preparing', config['version'], 'with yt-dlp', config['packages'][0][1])
        else:
            print('Already current')
    elif sys.argv[1] == 'feed':
        config = json.loads(dest.read_text()) if dest.exists() else dict(BASE, previous=[], commit='local')
        data = feed(config, DIST / 'Playdrop.ipa')
        (DIST / 'source.json').write_text(json.dumps(data, indent=2) + '\n')
        (DIST / 'notes.txt').write_text(config['notes'] + '\n')
        (DIST / 'version.txt').write_text(config['version'] + '\n')
        (DIST / 'Playdrop.png').write_bytes((ROOT / 'Art/Playdrop.png').read_bytes())
    else:
        raise SystemExit('Use plan or feed')


if __name__ == '__main__':
    main()
