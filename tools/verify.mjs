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
const gymOnly = process.argv.includes('--gym');

async function run(command, args, marker, checkEnv = env) {
  console.log('Checking', args.join(' '));
  const child = spawn(command, args, {env: checkEnv, timeout: rendered ? 600_000 : 180_000});
  let output = '';
  for (const stream of [child.stdout, child.stderr]) stream.on('data', data => {
    output += data;
    // A failed SceneTree coroutine can leave Godot waiting forever.
    if (data.toString().includes('SCRIPT ERROR:')) child.kill();
  });
  const [code] = await once(child, 'close');
  if (code !== 0 || !output.includes(marker) || /SCRIPT ERROR|Parse Error|Failed to load|JOURNEY FAIL|^ERROR:/m.test(output)) {
    throw new Error(`${args.join(' ')} failed (exit ${code})\n${output}`);
  }
  if (marker) console.log(marker);
}

const godot = (args, marker = '') => run(env.GODOT_BIN || 'godot', ['--headless', ...args], marker);

function isolatedGodot(script, marker) {
  const saveHome = mkdtempSync(join(home, 'save-'));
  const checkEnv = {...env, XDG_DATA_HOME: saveHome, POKE_QA_HOME: saveHome};
  return run(env.GODOT_BIN || 'godot', ['--headless', '--fixed-fps', '60', '--script', `res://tests/${script}.gd`], marker, checkEnv);
}

try {
  await godot(['--import']);
  if (!journeyOnly && !gymOnly) {
    await godot(['--quit']);
    await godot(['--script', 'res://tests/state_test.gd'], 'State tests: 0 failure(s)');
    await godot(['--script', 'res://tests/moves_test.gd'], 'Move tutor tests: 0 failure(s)');
    for (const name of ['walk', 'story', 'free', 'interior']) {
      const scene = name === 'interior' ? ['res://overworld/interior.tscn'] : [];
      await godot(['--fixed-fps', '60', ...scene, '--', '--' + name + '-test'], name.toUpperCase() + 'TEST PASS');
    }
    await isolatedGodot('field_test', 'FIELD PASS');
    await isolatedGodot('walking_test', 'WALKING PASS');
    await isolatedGodot('economy_test', 'ECONOMY PASS');
    await isolatedGodot('navigation_test', 'NAVIGATION PASS');
    await isolatedGodot('journal_test', 'JOURNAL PASS');
    await isolatedGodot('frontier_test', 'FRONTIER PASS');
    await isolatedGodot('survey_test', 'SURVEY PASS');
    await isolatedGodot('profile_test', 'Profile tests: 0 failure(s)');
    await isolatedGodot('start_menu_test', 'START MENU PASS');
  }
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  env.POKE_SIDECAR_PORT = String(server.address().port);
  env.POKE_SIDECAR_URL = 'http://127.0.0.1:' + env.POKE_SIDECAR_PORT;
  if (!journeyOnly && !gymOnly) {
    await run(process.execPath, ['tests/integration.mjs'], 'INTEGRATION PASS');
    await run(process.execPath, ['tests/wild-integration.mjs'], 'WILD INTEGRATION PASS');
  }
  if (!gymOnly) {
    const display = rendered ? ['--disable-vsync', '--audio-driver', 'Dummy'] : ['--headless'];
    if (rendered) {
      await run(env.GODOT_BIN || 'godot', [...display, '--script', 'res://tests/audio_test.gd'], 'AUDIO PASS');
    }
    await run(env.GODOT_BIN || 'godot', [...display, '--fixed-fps', '60', '--script', 'res://tests/journey.gd'], 'JOURNEY PASS');
    await godot(['--fixed-fps', '60', '--script', 'res://tests/edge_cases.gd'], 'EDGE CASES PASS');
  }
  if (!journeyOnly) {
    await isolatedGodot('gym_test', 'GYM PASS');
    await isolatedGodot('gym_battle', 'GYM BATTLE PASS');
    await isolatedGodot('summit_battle', 'SUMMIT PASS');
    await isolatedGodot('cup_test', 'CUP PASS');
  }
  await new Promise(resolve => server.close(resolve));
  if (!gymOnly) await godot(['--script', 'res://tests/recovery.gd', '--', '--test-battle'], 'RECOVERY PASS');
} finally {
  if (server.listening) server.close();
  if (rendered) console.log('Screenshots:', home);
  else rmSync(home, {recursive: true, force: true});
}
