"""Assemble the device bundle (without the Swift executable) from pinned distributions."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / '.build'
DEVICE = BUILD / 'python/Python.xcframework/ios-arm64'
BUNDLE = BUILD / 'Payload/Playdrop.app'
IDENTIFIER = 'app.playdrop.offline'
CONFIG = json.loads(Path(os.environ.get('PLAYDROP_PLAN', ROOT / 'Scripts/version.json')).read_text())
PACKAGES = CONFIG['packages']
MOTION = 'Playdrop uses tilt to rotate the fullscreen player. Motion data stays on this iPhone.'


def curl(url, dest):
    subprocess.run(['curl', '-fsSL', '--retry', '3', '--proto', '=https',
                    '--proto-redir', '=https', url, '-o', str(dest)], check=True)


def verify(path, expected):
    if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
        raise ValueError(f'Checksum mismatch for {path}. Delete only that cached file and retry.')


def fetch():
    wheels = BUILD / 'wheels'
    wheels.mkdir(parents=True, exist_ok=True)
    archive = BUILD / 'python.tar.gz'
    if not archive.exists():
        curl('https://github.com/beeware/Python-Apple-support/releases/download/'
             '3.13-b19/Python-3.13-iOS-support.b19.tar.gz', archive)
    verify(archive, 'f1d27dc103e12726381d23e564dca490ebd5ded1ef3d207dce8cdd2deff1dbb7')
    (BUILD / 'python').mkdir(exist_ok=True)
    subprocess.run(['tar', '-xzf', str(archive), '-C', str(BUILD / 'python')], check=True)
    for package, version, digest in PACKAGES:
        name = package.replace('-', '_') + '-' + version + '-py3-none-any.whl'
        wheel = wheels / name
        if not wheel.exists():
            metadata = wheels / (name + '.json')
            curl(f'https://pypi.org/pypi/{package}/{version}/json', metadata)
            url = next(x['url'] for x in json.loads(metadata.read_text())['urls'] if x['filename'] == name)
            curl(url, wheel)
        verify(wheel, digest)
        yield wheel


def assemble():
    packages = list(fetch())
    if BUNDLE.exists():
        shutil.rmtree(BUNDLE)
    frameworks = BUNDLE / 'Frameworks'
    frameworks.mkdir(parents=True)
    shutil.copytree(DEVICE / 'Python.framework', frameworks / 'Python.framework',
                    ignore=shutil.ignore_patterns('Headers', 'Modules', '_CodeSignature'))
    lib = BUNDLE / 'python/lib'
    for tree in (DEVICE.parent / 'lib', DEVICE / 'lib-arm64'):
        shutil.copytree(tree, lib, dirs_exist_ok=True, ignore=shutil.ignore_patterns(
            'libpython*.dylib', '__pycache__', '_test*.so', '_ctypes_test*.so', 'xx*.so'))
    std = lib / 'python3.13'
    template = plistlib.loads((DEVICE.parent / 'build/iOS-dylib-Info-template.plist').read_bytes())
    # CPython's AppleFrameworkLoader resolves .fwork pointers relative to the app root.
    for module in (std / 'lib-dynload').glob('*.so'):
        name = module.name.partition('.')[0]
        target = frameworks / (name + '.framework')
        target.mkdir()
        binary = target / name
        module.rename(binary)
        binary.chmod(0o755)
        info = dict(template, CFBundleExecutable=name, CFBundlePackageType='FMWK',
                    CFBundleIdentifier=IDENTIFIER + '.py' + name.replace('_', '-'))
        (target / 'Info.plist').write_bytes(plistlib.dumps(info))
        reference = module.with_suffix('.fwork')
        reference.write_text(str(binary.relative_to(BUNDLE)) + '\n')
        (target / (name + '.origin')).write_text(str(reference.relative_to(BUNDLE)) + '\n')
    site = std / 'site-packages'
    site.mkdir(exist_ok=True)
    for wheel in packages:
        with zipfile.ZipFile(wheel) as z:
            z.extractall(site, [item for item in z.namelist() if '.data/' not in item])
    shutil.copy2(ROOT / 'App/engine.py', site)
    shutil.copy2(ROOT / 'App/engine_loader.py', site)
    for icon in (ROOT / 'Art').glob('Icon*.png'):
        shutil.copy2(icon, BUNDLE)
    info = dict(CFBundleName='Playdrop', CFBundleDisplayName='Playdrop', CFBundleExecutable='Playdrop',
                CFBundleIdentifier=IDENTIFIER, CFBundleInfoDictionaryVersion='6.0',
                CFBundlePackageType='APPL', CFBundleShortVersionString=CONFIG['version'], CFBundleVersion=CONFIG['build'],
                AppRevision=CONFIG.get('commit', 'local'), EngineVersion=PACKAGES[0][1], ReleaseNotes=CONFIG['notes'], NSMotionUsageDescription=MOTION,
                CFBundleDevelopmentRegion='en', MinimumOSVersion='17.0', UIDeviceFamily=[1],
                CFBundleSupportedPlatforms=['iPhoneOS'], LSRequiresIPhoneOS=True,
                UIBackgroundModes=['processing'], BGTaskSchedulerPermittedIdentifiers=['app.playdrop.offline.prepare'],
                UIRequiredDeviceCapabilities=['arm64'], UILaunchScreen={},
                UIApplicationSceneManifest=dict(UIApplicationSupportsMultipleScenes=False),
                CFBundleIcons=dict(CFBundlePrimaryIcon=dict(CFBundleIconFiles=['Icon60','Icon40','Icon29'])),
                UISupportedInterfaceOrientations=['UIInterfaceOrientation' + direction for direction in
                                                  ('Portrait', 'LandscapeLeft', 'LandscapeRight')])
    (BUNDLE / 'Info.plist').write_bytes(plistlib.dumps(info))
    for name in ('_ssl', '_socket', 'zlib', '_hashlib'):
        assert (frameworks / (name + '.framework') / name).is_file(), name
    assert not list(BUNDLE.rglob('*.so'))
    assert (site / 'yt_dlp_ejs/yt/solver/core.min.js').is_file()
    assert (site / 'certifi/cacert.pem').is_file()
    print('Prepared', len(list(frameworks.glob('*.framework'))), 'frameworks for iPhone.')


if __name__ == '__main__':
    assemble()
