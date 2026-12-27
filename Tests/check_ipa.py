"""Check the shipped archive independently of the staging directory."""
import plistlib
from pathlib import Path
import zipfile

ipa = Path(__file__).resolve().parents[1] / 'dist' / 'Playdrop.ipa'
root = 'Payload/Playdrop.app/'
with zipfile.ZipFile(ipa) as archive:
    assert archive.testzip() is None
    names = set(archive.namelist())
    assert all(name.startswith('Payload/') and '..' not in name.split('/') for name in names)
    assert not any(name.endswith(('.so', '.pyc')) for name in names)
    info = plistlib.loads(archive.read(root + 'Info.plist'))
    assert info['AppRevision']
    assert info['UIBackgroundModes'] == ['processing']
    assert info['BGTaskSchedulerPermittedIdentifiers'] == ['app.playdrop.offline.prepare']
    assert b'PreparePlaydropUpdate' in archive.read(root + 'Metadata.appintents/extract.actionsdata')
    assert archive.read(root + 'python/lib/python3.13/site-packages/engine_loader.py') == (ipa.parents[1] / 'App/engine_loader.py').read_bytes()
    assert info['MinimumOSVersion'] == '17.0'
    assert info['UIDeviceFamily'] == [1]
    for suffix in ('@2x.png', '@3x.png'):
        assert root + 'Icon60' + suffix in names
    pointers = [name for name in names if name.endswith('.fwork')]
    assert pointers
    for name in pointers:
        target = archive.read(name).decode().strip()
        assert root + target in names
        assert root + archive.read(root + target + '.origin').decode().strip() == name
    for name in sorted(names):
        if not (name.endswith('.framework/Info.plist') or name == root + 'Info.plist'):
            continue
        directory = name[:-len('Info.plist')]
        binary = directory + plistlib.loads(archive.read(name))['CFBundleExecutable']
        assert archive.getinfo(binary).external_attr >> 16 & 0o111, binary
        image = archive.read(binary)
        if image[:4] == bytes.fromhex('cafebabe'):
            # The BeeWare framework wraps its sole arm64 slice in a fat header.
            assert image[4:12] == bytes.fromhex('000000010100000c'), binary
            offset = int.from_bytes(image[16:20], 'big')
            image = image[offset:]
        assert image[:8] == bytes.fromhex('cffaedfe0c000001'), binary
        assert directory + '_CodeSignature/CodeResources' in names
    site = root + 'python/lib/python3.13/site-packages/'
    for path in ('engine.py', 'yt_dlp/YoutubeDL.py', 'certifi/cacert.pem', 'yt_dlp_ejs/yt/solver/core.min.js'):
        assert site + path in names
    assert archive.read(site + 'engine.py') == (ipa.parents[1] / 'App/engine.py').read_bytes()
print('Verified ARM64 IPA and', len(pointers), 'Python module references.')
