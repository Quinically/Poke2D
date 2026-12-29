// Run all checks against an ephemeral server and disposable Godot save.
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import {mkdtempSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createSidecarServer} from '../sidecar/server.mjs';

const home = mkdtempSync(join(tmpdir(), 'poke2d-'));
const env = {...process.env, XDG_DATA_HOME: home, POKE_QA_HOME: home};
const server = createSidecarServer({defaultSeed: [1, 2, 3, 4]});
const rendered = process.argv.includes('--render');
const journeyOnly = process.argv.includes('--journey');

async function run(command, args, marker) {
  console.log('Checking', args.join(' '));
  const child = spawn(command, args, {env, timeout: 180_000});
  let output = '';
  for (const stream of [child.stdout, child.stderr]) stream.on('data', data => { output += data; });
  const [code] = await once(child, 'close');
  if (code !== 0 || !output.includes(marker) || /SCRIPT ERROR|Parse Error|Failed to load|JOURNEY FAIL|^ERROR:/m.test(output)) {
    throw new Error(`${args.join(' ')} failed (exit ${code})\n${output}`);
  }
  if (marker) console.log(marker);
}

const godot = (args, marker = '') => run(env.GODOT_BIN || 'godot', ['--headless', ...args], marker);
try {
  await godot(['--import']);
  if (!journeyOnly) {
    await godot(['--quit']);
    await godot(['--script', 'res://tests/state_test.gd'], 'State tests: 0 failure(s)');
    await godot(['--script', 'res://tests/moves_test.gd'], 'Move tutor tests: 0 failure(s)');
    for (const name of ['walk', 'story', 'free', 'interior']) {
      const scene = name === 'interior' ? ['res://overworld/interior.tscn'] : [];
      await godot(['--fixed-fps', '60', ...scene, '--', '--' + name + '-test'], name.toUpperCase() + 'TEST PASS');
    }
  }
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  env.POKE_SIDECAR_PORT = String(server.address().port);
  env.POKE_SIDECAR_URL = 'http://127.0.0.1:' + env.POKE_SIDECAR_PORT;
  if (!journeyOnly) {
    await run(process.execPath, ['tests/integration.mjs'], 'INTEGRATION PASS');
    await run(process.execPath, ['tests/wild-integration.mjs'], 'WILD INTEGRATION PASS');
  }
  const display = rendered ? ['--disable-vsync', '--audio-driver', 'Dummy'] : ['--headless'];
  await run(env.GODOT_BIN || 'godot', [...display, '--fixed-fps', '60', '--script', 'res://tests/journey.gd'], 'JOURNEY PASS');
  await godot(["--fixed-fps", "60", "--script", "res://tests/edge_cases.gd"], "EDGE CASES PASS");
  await new Promise(resolve => server.close(resolve));
  await godot(['--script', 'res://tests/recovery.gd', '--', '--test-battle'], 'RECOVERY PASS');
} finally {
  if (server.listening) server.close();
  if (rendered) console.log('Screenshots:', home);
  else rmSync(home, {recursive: true, force: true});
}
