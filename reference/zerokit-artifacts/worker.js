#!/usr/bin/env node
/**
 * Persistent Codex Worker
 *
 * Launches codex --dangerously-bypass-approvals-and-sandbox in a tmux split pane
 * (full TUI, session history, resume-able). Delivers tasks via tmux send-keys,
 * polls for done.json signals. Reuses the same pane across tasks.
 *
 * Usage:
 *   node worker.js start              — start the pane (called by start.sh)
 *   node worker.js send <task-file>   — send a task file path to the running pane
 *   node worker.js poll <task-id>     — poll until done.json appears for task-id
 *   node worker.js status             — print pane health + task summary
 */

import { execFileSync, execFile } from 'child_process';
import { promisify } from 'util';
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const execFileAsync = promisify(execFile);
const sleep = (ms) => new Promise(r => setTimeout(r, ms));

// Detect git root dynamically; fall back to script's directory
let CWD;
try {
  CWD = execFileSync('git', ['rev-parse', '--show-toplevel'], { encoding: 'utf8' }).trim();
} catch {
  CWD = path.resolve(__dirname, '../../..');
}
const PANE_FILE   = path.join(CWD, '.omc/persistent-codex/pane-id.txt');
const TASKS_DIR   = path.join(CWD, '.omc/state/team/persistent-codex/tasks');
const DONE_DIR    = path.join(CWD, '.omc/persistent-codex/signals');
const CODEX_BIN   = 'codex';
const CODEX_ARGS  = ['--dangerously-bypass-approvals-and-sandbox'];
const TMUX_SESSION = 'codex-worker';

// ── tmux helpers ─────────────────────────────────────────────────────────────

async function capturePane(paneId) {
  try {
    const r = await execFileAsync('tmux', ['capture-pane', '-t', paneId, '-p', '-S', '-80']);
    return r.stdout;
  } catch { return ''; }
}

function paneAlive(paneId) {
  try {
    const r = execFileSync('tmux', ['display-message', '-t', paneId, '-p', '#{pane_id}'],
      { encoding: 'utf8', stdio: ['pipe','pipe','pipe'] });
    return r.trim().startsWith('%');
  } catch { return false; }
}

function paneLooksReady(captured) {
  const lines = captured.split('\n').map(l => l.replace(/\r/g,'').trim()).filter(Boolean);
  const tail = lines.slice(-20);
  if (tail.some(l => /^\s*[›>❯]\s*/u.test(l))) return true;
  if (tail.some(l => /\bgpt-[\w.-]+\b/i.test(l) || /\b\d+% left\b/i.test(l))) return true;
  return false;
}

function paneHasTrustPrompt(captured) {
  const lines = captured.split('\n').map(l => l.replace(/\r/g,'').trim()).filter(Boolean);
  const tail = lines.slice(-12);
  return tail.some(l => /Do you trust the contents of this directory/i.test(l));
}

function paneHasActiveTask(captured) {
  const lines = captured.split('\n').map(l => l.replace(/\r/g,'').trim()).filter(Boolean);
  const tail = lines.slice(-40);
  return tail.some(l => /esc to interrupt/i.test(l)) ||
         tail.some(l => /background terminal running/i.test(l));
}

async function waitForReady(paneId, timeoutMs = 30000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    const captured = await capturePane(paneId);
    if (paneHasTrustPrompt(captured)) {
      await execFileAsync('tmux', ['send-keys', '-t', paneId, '']);
      await execFileAsync('tmux', ['send-keys', '-t', paneId, 'Enter']);
      await sleep(300);
      continue;
    }
    if (paneLooksReady(captured)) return true;
    await sleep(400);
  }
  return false;
}

async function sendTask(paneId, message) {
  const sendKey = async (key) => {
    await execFileAsync('tmux', ['send-keys', '-t', paneId, key]);
  };

  // If pane is busy, send Tab first (runtime-cli pattern)
  const initial = await capturePane(paneId);
  const busy = paneHasActiveTask(initial);

  await execFileAsync('tmux', ['send-keys', '-t', paneId, '-l', '--', message]);
  await sleep(150);

  for (let round = 0; round < 6; round++) {
    await sleep(100);
    if (round === 0 && busy) {
      await sendKey('Tab'); await sleep(80); await sendKey('C-m');
    } else {
      await sendKey('C-m'); await sleep(200); await sendKey('C-m');
    }
    await sleep(140);
    const check = await capturePane(paneId);
    // Message consumed = no longer visible in pane tail
    if (!check.includes(message.slice(0, 40))) return true;
    await sleep(140);
  }
  await sendKey('C-m');
  return true;
}

// ── start ─────────────────────────────────────────────────────────────────────

async function cmdStart() {
  // Already running?
  if (fs.existsSync(PANE_FILE)) {
    const existing = fs.readFileSync(PANE_FILE, 'utf8').trim();
    if (paneAlive(existing)) {
      console.log(`Codex already running in pane ${existing}`);
      return existing;
    }
    console.log('Stale pane, restarting...');
    fs.unlinkSync(PANE_FILE);
  }

  // Create a dedicated tmux session for Codex
  const cmd = [CODEX_BIN, ...CODEX_ARGS].join(' ');

  // Kill stale session if it exists but has no live pane
  try { await execFileAsync('tmux', ['kill-session', '-t', TMUX_SESSION]); } catch {}

  // Create new detached session running codex
  await execFileAsync('tmux', [
    'new-session', '-d', '-s', TMUX_SESSION, '-c', CWD,
    '--', 'bash', '-c', `${cmd}; echo "[codex exited — press any key]"; read`
  ]);

  // Get the pane ID of the new session
  const r = await execFileAsync('tmux', [
    'display-message', '-t', TMUX_SESSION, '-p', '#{pane_id}'
  ]);
  const paneId = r.stdout.trim();
  fs.mkdirSync(path.dirname(PANE_FILE), { recursive: true });
  fs.writeFileSync(PANE_FILE, paneId);

  // Open a new kitty window attached to this session.
  // Use bash -c + disown to fully detach from the current process/tmux environment.
  try {
    // Amber foreground (#FFB347) visually distinguishes Codex from the default Claude terminal
    execFileSync('bash', ['-c',
      `kitty --title 'Codex Worker' --override 'foreground=#FFB347' --override 'background=#1a1200' -- tmux attach -t ${TMUX_SESSION} &disown`
    ], { env: process.env, stdio: 'ignore' });
    console.log('Opened Codex in a new kitty window.');
  } catch {
    console.log(`Could not open kitty — attach manually: tmux attach -t ${TMUX_SESSION}`);
  }

  console.log(`Codex pane started: ${paneId}`);

  // Wait for codex TUI to be ready
  process.stdout.write('Waiting for Codex TUI...');
  const ready = await waitForReady(paneId, 30000);
  console.log(ready ? ' ready.' : ' timed out (may still be starting).');

  return paneId;
}

// ── send ──────────────────────────────────────────────────────────────────────

async function cmdSend(taskFile) {
  if (!fs.existsSync(PANE_FILE)) {
    console.error('No pane running. Run: node worker.js start');
    process.exit(1);
  }
  const paneId = fs.readFileSync(PANE_FILE, 'utf8').trim();
  if (!paneAlive(paneId)) {
    console.error(`Pane ${paneId} is dead. Run: node worker.js start`);
    process.exit(1);
  }

  const task = JSON.parse(fs.readFileSync(taskFile, 'utf8'));
  fs.mkdirSync(DONE_DIR, { recursive: true });

  const donePath = path.join(DONE_DIR, `${task.id}.done.json`);
  if (fs.existsSync(donePath)) fs.unlinkSync(donePath);

  // Write full instruction to a file — avoids tmux send-keys buffer limit (~4KB)
  // Codex reads the file directly; only a short pointer is sent via send-keys.
  const instructionFile = path.join(CWD, `.omc/persistent-codex/signals/${task.id}.task.md`);
  const fullInstruction =
    `# Task #${task.id}: ${task.subject}\n\n` +
    `${task.description}\n\n` +
    `---\n\n` +
    `## Completion protocol\n\n` +
    `When fully done, write this exact JSON to .omc/persistent-codex/signals/${task.id}.done.json:\n` +
    `{"taskId":"${task.id}","status":"completed","completedAt":"<ISO timestamp>"}\n\n` +
    `Do not exit after writing it. Wait for the next task.`;
  fs.writeFileSync(instructionFile, fullInstruction);

  // Send a short pointer — well within send-keys limits
  const pointer = `Please read and execute the task in ${instructionFile}`;

  console.log(`Sending task #${task.id} to pane ${paneId}...`);
  await sendTask(paneId, pointer);
  console.log('Task sent.');
}

// ── poll ──────────────────────────────────────────────────────────────────────

async function cmdPoll(taskId, timeoutMs = 600000) {
  const donePath = path.join(DONE_DIR, `${taskId}.done.json`);
  const deadline = Date.now() + timeoutMs;
  process.stdout.write(`Polling for task #${taskId} completion`);
  while (Date.now() < deadline) {
    if (fs.existsSync(donePath)) {
      const result = JSON.parse(fs.readFileSync(donePath, 'utf8'));
      console.log(`\nDone: ${JSON.stringify(result)}`);
      return result;
    }
    process.stdout.write('.');
    await sleep(3000);
  }
  console.log('\nTimeout waiting for done signal.');
  process.exit(1);
}

// ── status ────────────────────────────────────────────────────────────────────

async function cmdStatus() {
  console.log('=== Persistent Codex Worker ===\n');

  if (!fs.existsSync(PANE_FILE)) {
    console.log('Pane:   not started');
  } else {
    const paneId = fs.readFileSync(PANE_FILE, 'utf8').trim();
    const alive = paneAlive(paneId);
    console.log(`Pane:   ${paneId} (${alive ? 'alive' : 'DEAD'})`);
    if (alive) {
      const cap = await capturePane(paneId);
      const ready = paneLooksReady(cap);
      const busy  = paneHasActiveTask(cap);
      console.log(`State:  ${busy ? 'working' : ready ? 'idle/ready' : 'unknown'}`);
    }
  }

  console.log('\n--- Tasks ---');
  if (!fs.existsSync(TASKS_DIR)) {
    console.log('No tasks yet');
  } else {
    const files = fs.readdirSync(TASKS_DIR).filter(f => f.endsWith('.json')).sort();
    if (!files.length) { console.log('No tasks'); }
    for (const f of files) {
      const t = JSON.parse(fs.readFileSync(path.join(TASKS_DIR, f), 'utf8'));
      const donePath = path.join(DONE_DIR, `${t.id}.done.json`);
      const done = fs.existsSync(donePath);
      const icon = done ? '✓' : t.status === 'in_progress' ? '▶' : '○';
      console.log(`${icon} [${t.id}] ${(done ? 'completed' : t.status).padEnd(12)} ${t.subject}`);
    }
  }
}

// ── main ──────────────────────────────────────────────────────────────────────

const [,, cmd, ...args] = process.argv;
(async () => {
  switch (cmd) {
    case 'start':  await cmdStart(); break;
    case 'send':   await cmdSend(args[0]); break;
    case 'poll':   await cmdPoll(args[0], parseInt(args[1] || '600000')); break;
    case 'status': await cmdStatus(); break;
    default:
      console.error('Usage: node worker.js <start|send <file>|poll <id>|status>');
      process.exit(1);
  }
})().catch(err => { console.error(err.message); process.exit(1); });
