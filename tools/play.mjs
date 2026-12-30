// Start the battle sidecar (or reuse a healthy one) and launch Godot.
//
//   node tools/play.mjs [-- <godot args>]   e.g. node tools/play.mjs --headless --quit
//
// Extra argv is forwarded to Godot after `--path <repo>`. The sidecar is
// closed when the game exits, including on Ctrl+C / SIGTERM.

import {spawn} from 'node:child_process';
import {mkdirSync} from 'node:fs';
import {constants as signalConstants, homedir} from 'node:os';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const HOST = '127.0.0.1';
const portable = process.env.POKE_PORTABLE === '1' && ['linux', 'win32'].includes(process.platform);
const portableLinux = portable && process.platform === 'linux';
let PORT = portable ? 0 : Number(process.env.POKE_SIDECAR_PORT ?? 8765);
const healthURL = () => `http://${HOST}:${PORT}/health`;
const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const GODOT_BIN = process.env.GODOT_BIN || (portableLinux ? path.join(repoRoot, 'Poke2D') : 'godot');

// The sidecar writes logs relative to cwd. Godot gets the package cwd below.
if (portableLinux) {
  const stateHome = process.env.XDG_STATE_HOME ?? '';
  const stateDir = path.join(path.isAbsolute(stateHome) ? stateHome : path.join(homedir(), '.local', 'state'), 'Poke2D');
  mkdirSync(stateDir, {recursive: true, mode: 0o700});
  process.chdir(stateDir);
} else {
  process.chdir(repoRoot);
}
const {createSidecarServer} = await import('../sidecar/server.mjs');

let server = null; // sidecar server we own (null when reusing someone else's)
let owned = false;
let child = null;
let receivedSignal = null;
let forceKillTimer = null;

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const exitCodeForSignal = (signal) => 128 + (signalConstants.signals?.[signal] ?? 1);

async function isHealthy(timeoutMs = 700) {
  try {
    const res = await fetch(healthURL(), {signal: AbortSignal.timeout(timeoutMs)});
    if (!res.ok) return false;
    const body = await res.json().catch(() => null);
    return body?.ok === true && body.format === 'gen8customgame' && Number.isInteger(body.battles);
  } catch {
    return false;
  }
}

async function waitForHealthy(timeoutMs) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (await isHealthy(500)) return true;
    await sleep(100);
  }
  return false;
}

function listenOnce(srv) {
  return new Promise((resolve, reject) => {
    const onError = (err) => reject(err);
    srv.once('error', onError);
    srv.listen(PORT, HOST, () => {
      srv.removeListener('error', onError);
      resolve();
    });
  });
}

async function ensureSidecar() {
  if (!portable && await isHealthy()) {
    console.log(`[play] reusing healthy Poke2D sidecar on ${healthURL()}`);
    return;
  }

  const srv = createSidecarServer();
  try {
    await listenOnce(srv);
  } catch (err) {
    if (err.code !== 'EADDRINUSE') {
      throw new Error(`failed to start sidecar on ${HOST}:${PORT}: ${err.message}`);
    }
    // Port was taken between our probe and listen. Reuse it only if it is a
    // healthy Poke2D sidecar; never terminate an unrelated process.
    if (await waitForHealthy(3000)) {
      console.log(`[play] reusing healthy Poke2D sidecar on ${healthURL()}`);
      return;
    }
    throw new Error(
      `${HOST}:${PORT} is already in use by a process that is not a healthy Poke2D sidecar ` +
        `(GET /health did not return {ok:true, format:...}). Stop that process and retry.`,
    );
  }

  if (portable) {
    PORT = srv.address().port;
    process.env.POKE_SIDECAR_PORT = String(PORT);
  }
  server = srv;
  owned = true;
  server.on('error', (err) => console.error('[play] sidecar error:', err.message));

  if (!(await waitForHealthy(10000))) {
    throw new Error(`sidecar did not become ready at ${healthURL()} within 10s`);
  }
  console.log(`[play] sidecar listening on http://${HOST}:${PORT}`);
}

function closeOwnedServer() {
  if (!owned || !server) return Promise.resolve();
  const srv = server;
  owned = false;
  server = null;
  return new Promise((resolve) => {
    const timer = setTimeout(resolve, 3000);
    srv.close(() => {
      clearTimeout(timer);
      resolve();
    });
    srv.closeAllConnections?.();
  });
}

function runGodot(extraArgs) {
  return new Promise((resolve) => {
    let settled = false;
    const done = (result) => {
      if (!settled) {
        settled = true;
        resolve(result);
      }
    };
    try {
      child = spawn(GODOT_BIN, portable ? extraArgs : ['--path', repoRoot, ...extraArgs], {
        cwd: repoRoot,
        stdio: 'inherit',
      });
    } catch (err) {
      done({spawnError: err});
      return;
    }
    child.on('error', (err) => done({spawnError: err}));
    child.on('exit', (code, signal) => {
      if (forceKillTimer) clearTimeout(forceKillTimer);
      done({code, signal});
    });
  });
}

function handleSignal(signal) {
  if (receivedSignal) {
    // Second signal: stop waiting for the game and force it down.
    child?.kill('SIGKILL');
    void closeOwnedServer().then(() => process.exit(exitCodeForSignal(signal)));
    return;
  }
  receivedSignal = signal;
  if (child && child.exitCode === null && child.signalCode === null) {
    child.kill(signal);
    forceKillTimer = setTimeout(() => child?.kill('SIGKILL'), 5000);
    forceKillTimer.unref?.();
  }
  // If the game has not spawned yet, main() observes receivedSignal and
  // aborts before launching (closing any sidecar we own).
}
process.on('SIGINT', () => handleSignal('SIGINT'));
process.on('SIGTERM', () => handleSignal('SIGTERM'));

async function main() {
  await ensureSidecar();
  if (receivedSignal) {
    await closeOwnedServer();
    process.exit(exitCodeForSignal(receivedSignal));
  }

  console.log(`[play] launching: ${GODOT_BIN} ${process.argv.slice(2).join(' ')}`.trim());
  const result = await runGodot(process.argv.slice(2));

  let code;
  if (result.spawnError) {
    const hint =
      result.spawnError.code === 'ENOENT'
        ? ` '${GODOT_BIN}' not found on PATH. Install Godot 4.x or set GODOT_BIN to its path.`
        : '';
    throw new Error(`failed to start Godot: ${result.spawnError.message}.${hint}`);
  } else if (receivedSignal) {
    code = exitCodeForSignal(receivedSignal);
  } else if (result.signal) {
    code = exitCodeForSignal(result.signal);
  } else {
    code = result.code ?? 1;
  }

  await closeOwnedServer();
  process.exit(code);
}

try {
  await main();
} catch (err) {
  console.error(`[play] error: ${err?.message ?? err}`);
  await closeOwnedServer().catch(() => {});
  process.exit(receivedSignal ? exitCodeForSignal(receivedSignal) : 1);
}
