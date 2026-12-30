"""Build the portable Windows 11 x64 ZIP on Linux after npm ci."""
from pathlib import Path
from hashlib import sha256
import os
import shutil
import subprocess
import tempfile
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[2]
CACHE = Path.home() / '.cache' / 'poke2d-win'
CACHE.mkdir(parents=True, exist_ok=True)
NODE = 'node-v22.24.0-win-x64'
TEMPLATE = 'windows_release_x86_64.exe'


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


def runtimes(game, notices):
    exe = CACHE / TEMPLATE
    if not exe.exists():
        archive = download('templates.tpz',
            'https://github.com/godotengine/godot-builds/releases/download/4.8-stable/Godot_v4.8-stable_export_templates.tpz',
            'b8469c093e25fab3b78c8e3e12474cd962550116ba363eac7bb83adc9c730c78')
        with ZipFile(archive) as z:
            exe.write_bytes(z.read('templates/' + TEMPLATE))
        archive.unlink()
    verify(exe, '582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb')
    shutil.copyfile(exe, game / 'Poke2D.exe')
    node = download('node.zip', f'https://nodejs.org/dist/v22.24.0/{NODE}.zip',
        '4263b6f719b291ceec663d4416100e745429f3981e76eb97d362409e635e3366')
    with ZipFile(node) as z:
        (game / 'node.exe').write_bytes(z.read(f'{NODE}/node.exe'))
        (notices / 'Node.txt').write_bytes(z.read(f'{NODE}/LICENSE'))
    for package, candidates in {
        'Go': [Path(subprocess.check_output(['go','env','GOROOT'], text=True).strip()) / 'LICENSE', Path('/usr/share/licenses/go/LICENSE')],
        'Godot': [Path('/usr/share/licenses/godot/LICENSE'), ROOT / 'tools/windows/Godot.txt'],
        'Jersey10': [ROOT / 'assets/fonts/OFL.txt'],
    }.items():
        shutil.copyfile(next(p for p in candidates if p.exists()), notices / (package + '.txt'))


def export(stage, game):
    for name in ['assets', 'overworld', 'battle', 'state', 'data/cache']:
        shutil.copytree(ROOT / name, stage / name)
    shutil.copy(ROOT / 'project.godot', stage)
    shutil.copy(ROOT / 'tools/windows/export_presets.cfg', stage)
    for args in [['--import'], ['--export-pack', 'Windows', game / 'Poke2D.pck']]:
        result = subprocess.run(['godot', '--headless', *args], cwd=stage,
            env=dict(os.environ, XDG_DATA_HOME=str(stage.parent / 'userdata')),
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if result.returncode or 'ERROR:' in result.stdout:
            raise RuntimeError(result.stdout[-5000:])


def build(tmp):
    package = tmp / 'Poke2D'
    game = package / 'Game'
    notices = game / 'Licenses'
    notices.mkdir(parents=True)
    runtimes(game, notices)
    export(tmp / 'source', game)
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
    subprocess.run(['go', 'build', '-trimpath', '-ldflags=-s -w -H windowsgui',
        '-o', package / 'Play.exe', ROOT / 'tools/windows/launcher.go'],
        env=dict(os.environ, GOOS='windows', GOARCH='amd64', CGO_ENABLED='0'), check=True)
    shutil.copyfile(ROOT / 'tools/windows/Readme.txt', package / 'Readme.txt')
    output = ROOT / 'dist/Poke2D-Windows-x64.zip'
    output.parent.mkdir(exist_ok=True)
    with ZipFile(output, 'w', ZIP_DEFLATED, compresslevel=6) as z:
        for path in sorted(package.rglob('*')):
            if path.is_file():
                z.write(path, path.relative_to(tmp))
    print(output)


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as work:
        build(Path(work))
