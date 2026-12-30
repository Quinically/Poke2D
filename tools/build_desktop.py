"""Build a portable x64 desktop release from Linux after npm ci."""
import argparse
from pathlib import Path
from hashlib import sha256
import os
import shutil
import subprocess
import tempfile
import tarfile
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
# Keep using the original Windows builder cache to reuse its verified downloads.
CACHE = Path.home() / '.cache' / 'poke2d-win'
CACHE.mkdir(parents=True, exist_ok=True)
TEMPLATES = {
    'windows': ('windows_release_x86_64.exe', '582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb'),
    'linux': ('linux_release.x86_64', 'b82e14a8372e07ac58abf333459175bbe2c156e2c66258390dcc7adb4900a535'),
}


def verify(file, digest):
    with file.open('rb') as stream:
        result = sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            result.update(chunk)
    if result.hexdigest() != digest:
        raise RuntimeError(f'Checksum mismatch for {file}')


def download(name, url, digest):
    path = CACHE / name
    if not path.exists():
        partial = path.with_suffix('.part')
        subprocess.run(['curl', '-fsSL', '--retry', '2', url, '-o', partial], check=True)
        verify(partial, digest)
        partial.replace(path)
    verify(path, digest)
    return path


def runtimes(game, notices, platform):
    template, digest = TEMPLATES[platform]
    exe = CACHE / template
    if not exe.exists():
        archive = download('templates.tpz',
            'https://github.com/godotengine/godot-builds/releases/download/4.8-stable/Godot_v4.8-stable_export_templates.tpz',
            'b8469c093e25fab3b78c8e3e12474cd962550116ba363eac7bb83adc9c730c78')
        with ZipFile(archive) as z:
            exe.write_bytes(z.read('templates/' + template))
        archive.unlink()
    verify(exe, digest)
    if platform == 'linux':
        shutil.copyfile(exe, game / 'Poke2D')
        node = 'node-v22.24.0-linux-x64'
        filename = node + '.tar.xz'
        archive = download(filename, f'https://nodejs.org/dist/v22.24.0/{filename}',
            'd97f6cf3dcda8aac8401ffc168b0e6b6debb387a10816752e40e4bc88de33fa2')
        with tarfile.open(archive) as tar:
            for entry, target in [('bin/node', game / 'node'), ('LICENSE', notices / 'Node.txt')]:
                with tar.extractfile(f'{node}/{entry}') as src, target.open('wb') as dst:
                    shutil.copyfileobj(src, dst)
        for binary in ['node', 'Poke2D']:
            (game / binary).chmod(0o755)
    else:
        shutil.copyfile(exe, game / 'Poke2D.exe')
        node = 'node-v22.24.0-win-x64'
        archive = download('node.zip', f'https://nodejs.org/dist/v22.24.0/{node}.zip',
            '4263b6f719b291ceec663d4416100e745429f3981e76eb97d362409e635e3366')
        with ZipFile(archive) as z:
            (game / 'node.exe').write_bytes(z.read(f'{node}/node.exe'))
            (notices / 'Node.txt').write_bytes(z.read(f'{node}/LICENSE'))
    for package, candidates in {
        'Go': [Path(subprocess.check_output(['go','env','GOROOT'], text=True).strip()) / 'LICENSE', Path('/usr/share/licenses/go/LICENSE')],
        'Godot': [Path('/usr/share/licenses/godot/LICENSE'), ROOT / 'tools/windows/Godot.txt'],
        'Jersey10': [ROOT / 'assets/fonts/OFL.txt'],
    }.items():
        shutil.copyfile(next(p for p in candidates if p.exists()), notices / (package + '.txt'))


def export(stage, game, platform):
    for name in ['assets', 'overworld', 'battle', 'state', 'data/cache']:
        shutil.copytree(ROOT / name, stage / name)
    shutil.copy(ROOT / 'project.godot', stage)
    shutil.copy(ROOT / 'tools' / platform / 'export_presets.cfg', stage)
    for args in [['--import'], ['--export-pack', platform.title(), game / 'Poke2D.pck']]:
        result = subprocess.run(['godot', '--headless', *args], cwd=stage,
            env=dict(os.environ, XDG_DATA_HOME=str(stage.parent / 'userdata')),
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if result.returncode or 'ERROR:' in result.stdout:
            raise RuntimeError(result.stdout[-5000:])


def build(tmp, platform):
    package = tmp / 'Poke2D'
    game = package / 'Game'
    notices = game / 'Licenses'
    notices.mkdir(parents=True)
    runtimes(game, notices, platform)
    export(tmp / 'source', game, platform)
    for name in ['tools/play.mjs','sidecar/server.mjs','sidecar/protocol.mjs',
                 'sidecar/catch.mjs','sidecar/ai.mjs','sidecar/teams.mjs']:
        (game / name).parent.mkdir(exist_ok=True)
        shutil.copyfile(ROOT / name, game / name)
    # Only package the compiled simulator, its data, and its license.
    sim = Path('node_modules/pokemon-showdown')
    for name in ['config', 'data', 'lib', 'sim']:
        path = sim / 'dist' / name
        shutil.copytree(ROOT / path, game / path, ignore=shutil.ignore_patterns('*.map', '*.ts'))
    rng = Path('node_modules/ts-chacha20')
    shutil.copytree(ROOT / rng / 'build/src', game / rng / 'build/src', ignore=shutil.ignore_patterns('*.map', '*.ts'))
    for module in [sim, rng]:
        for name in ['LICENSE', 'package.json']:
            shutil.copyfile(ROOT / module / name, game / module / name)
    subprocess.run(['node', '--input-type=module', '-e',
        "const m = await import('./sidecar/server.mjs'); m.createSidecarServer().close()"],
        cwd=game, check=True)
    source = ROOT / 'tools' / platform
    binary = 'Play.exe' if platform == 'windows' else 'Play'
    flags = '-s -w -H windowsgui' if platform == 'windows' else '-s -w'
    subprocess.run(['go', 'build', '-trimpath', '-ldflags=' + flags,
        '-o', package / binary, source / 'launcher.go'],
        env=dict(os.environ, GOOS=platform, GOARCH='amd64', CGO_ENABLED='0'), check=True)
    shutil.copyfile(source / 'Readme.txt', package / 'Readme.txt')
    output = ROOT / 'dist' / ('Poke2D-Linux-x64.tar.gz' if platform == 'linux' else 'Poke2D-Windows-x64.zip')
    output.parent.mkdir(exist_ok=True)
    if platform == 'linux':
        with tarfile.open(output, 'w:gz', compresslevel=6) as tar:
            tar.add(package, arcname='Poke2D', filter=portable_metadata)
    else:
        with ZipFile(output, 'w', ZIP_DEFLATED, compresslevel=6) as z:
            for path in sorted(package.rglob('*')):
                if path.is_file():
                    z.write(path, path.relative_to(tmp))
    print(output)


def portable_metadata(entry):
    entry.uid = entry.gid = 0
    entry.uname = entry.gname = ''
    entry.mode = 0o755 if entry.isdir() or entry.mode & 0o111 else 0o644
    return entry


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('platform', choices=TEMPLATES, nargs='?', default='windows')
    with tempfile.TemporaryDirectory() as work:
        build(Path(work), parser.parse_args().platform)
