#!/usr/bin/env node
/**
 * Combined PostToolUse Hook: format + typecheck + debug-statement-warn
 *
 * Runs after every file edit. Sequential checks by language:
 *
 * JS/TS (.ts/.tsx/.js/.jsx):
 *   1. Auto-format via Biome or Prettier (project-local binary)
 *   2. TypeScript type check (tsc --noEmit)
 *   3. Console.log detection
 *
 * Python (.py):
 *   1. Auto-format + lint via ruff (project-local or uvx)
 *   2. print() detection
 *
 * Self-contained — no external plugin dependencies.
 */

'use strict';

const fs = require('fs');
const path = require('path');
const os = require('os');
const crypto = require('crypto');
const { execFileSync, spawnSync, execSync } = require('child_process');

const MAX_STDIN = 1024 * 1024;
const UNSAFE_PATH_CHARS = /[&|<>^%!]/;

// ── v8 Bug 1 fallback: direct-Claude-edit scope drift detector ──────
// Codex output is covered by /execute pre/post snapshots (the main path).
// This hook only catches direct Claude Edit / Write / MultiEdit changes
// against the active step packet's expected_files list.

function checkScopeDrift(input) {
  const editTools = new Set(['Edit', 'Write', 'MultiEdit']);
  if (!editTools.has(input.tool_name)) return null;

  const targetFile = input.tool_input && input.tool_input.file_path;
  if (!targetFile) return null;

  let worktreeRoot;
  try {
    worktreeRoot = execFileSync('git',
      ['-C', path.dirname(targetFile), 'rev-parse', '--show-toplevel'],
      { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }
    ).trim();
  } catch {
    return null;  // not in a git repo, skip
  }

  const worktreeId = crypto.createHash('sha256')
    .update(worktreeRoot).digest('hex').slice(0, 12);
  const stateFile = path.join(os.homedir(), '.bdc/state', `step-${worktreeId}.json`);
  if (!fs.existsSync(stateFile)) return null;

  let state;
  try {
    state = JSON.parse(fs.readFileSync(stateFile, 'utf8') || '{}');
  } catch {
    return null;
  }

  // TTL 2h: stale packet → treat as no active step
  if (state.started_at && (Date.now() / 1000 - state.started_at > 7200)) return null;

  if (!Array.isArray(state.expected_files) || state.expected_files.length === 0) return null;

  const baseDir = state.target_root || worktreeRoot;
  const relPath = path.relative(baseDir, targetFile);

  if (state.expected_files.includes(relPath)) return null;  // in list, no drift

  return { relPath, step: state.step || '?', tool: input.tool_name };
}

// ── JS/TS: Formatter resolution ──────────────────────────────────

const BIOME_CONFIGS = ['biome.json', 'biome.jsonc'];
const PRETTIER_CONFIGS = [
  '.prettierrc', '.prettierrc.json', '.prettierrc.js', '.prettierrc.cjs',
  '.prettierrc.mjs', '.prettierrc.yml', '.prettierrc.yaml', '.prettierrc.toml',
  'prettier.config.js', 'prettier.config.cjs', 'prettier.config.mjs'
];
const JS_PROJECT_ROOT_MARKERS = ['package.json', ...BIOME_CONFIGS, ...PRETTIER_CONFIGS];

// ── Python: Config markers ───────────────────────────────────────

const RUFF_CONFIGS = ['ruff.toml', '.ruff.toml'];
const PY_PROJECT_ROOT_MARKERS = ['pyproject.toml', ...RUFF_CONFIGS];

// ── Shared: find project root ────────────────────────────────────

function findProjectRoot(startDir, markers) {
  let dir = startDir;
  while (dir !== path.dirname(dir)) {
    for (const marker of markers) {
      if (fs.existsSync(path.join(dir, marker))) return dir;
    }
    dir = path.dirname(dir);
  }
  return startDir;
}

// ── JS/TS: Format ────────────────────────────────────────────────

function detectJsFormatter(projectRoot) {
  for (const cfg of BIOME_CONFIGS) {
    if (fs.existsSync(path.join(projectRoot, cfg))) return 'biome';
  }
  try {
    const pkg = JSON.parse(fs.readFileSync(path.join(projectRoot, 'package.json'), 'utf8'));
    if ('prettier' in pkg) return 'prettier';
  } catch {}
  for (const cfg of PRETTIER_CONFIGS) {
    if (fs.existsSync(path.join(projectRoot, cfg))) return 'prettier';
  }
  return null;
}

function resolveJsFormatterBin(projectRoot, formatter) {
  const binName = formatter === 'biome' ? 'biome' : 'prettier';
  const pkgName = formatter === 'biome' ? '@biomejs/biome' : 'prettier';
  const isWin = process.platform === 'win32';
  const localBin = path.join(projectRoot, 'node_modules', '.bin', isWin ? `${binName}.cmd` : binName);
  if (fs.existsSync(localBin)) return { bin: localBin, prefix: [] };
  const npxBin = isWin ? 'npx.cmd' : 'npx';
  return { bin: npxBin, prefix: [pkgName] };
}

function formatJsFile(filePath, resolvedPath) {
  const projectRoot = findProjectRoot(path.dirname(resolvedPath), JS_PROJECT_ROOT_MARKERS);
  const formatter = detectJsFormatter(projectRoot);
  if (!formatter) return;

  const resolved = resolveJsFormatterBin(projectRoot, formatter);
  const args = formatter === 'biome'
    ? [...resolved.prefix, 'check', '--write', resolvedPath]
    : [...resolved.prefix, '--write', resolvedPath];

  if (process.platform === 'win32' && resolved.bin.endsWith('.cmd')) {
    if (UNSAFE_PATH_CHARS.test(resolvedPath)) return;
    spawnSync(resolved.bin, args, {
      cwd: projectRoot, shell: true, stdio: 'pipe', timeout: 15000
    });
  } else {
    execFileSync(resolved.bin, args, {
      cwd: projectRoot, stdio: ['pipe', 'pipe', 'pipe'], timeout: 15000
    });
  }
}

// ── JS/TS: TypeScript check ──────────────────────────────────────

function typecheckFile(filePath, resolvedPath) {
  if (!/\.(ts|tsx)$/.test(filePath)) return;
  if (!fs.existsSync(resolvedPath)) return;

  let dir = path.dirname(resolvedPath);
  const root = path.parse(dir).root;
  let depth = 0;
  while (dir !== root && depth < 20) {
    if (fs.existsSync(path.join(dir, 'tsconfig.json'))) break;
    dir = path.dirname(dir);
    depth++;
  }
  if (!fs.existsSync(path.join(dir, 'tsconfig.json'))) return;

  try {
    const npxBin = process.platform === 'win32' ? 'npx.cmd' : 'npx';
    execFileSync(npxBin, ['tsc', '--noEmit', '--pretty', 'false'], {
      cwd: dir, encoding: 'utf8',
      stdio: ['pipe', 'pipe', 'pipe'], timeout: 30000
    });
  } catch (err) {
    const tscOutput = (err.stdout || '') + (err.stderr || '');
    const relPath = path.relative(dir, resolvedPath);
    const candidates = new Set([filePath, resolvedPath, relPath]);
    const relevantLines = tscOutput.split('\n')
      .filter(line => {
        for (const c of candidates) { if (line.includes(c)) return true; }
        return false;
      })
      .slice(0, 10);

    if (relevantLines.length > 0) {
      console.error('[Hook] TypeScript errors in ' + path.basename(filePath) + ':');
      relevantLines.forEach(line => console.error(line));
    }
  }
}

// ── JS/TS: Console.log check ─────────────────────────────────────

function checkConsoleLogs(filePath) {
  let content;
  try { content = fs.readFileSync(filePath, 'utf8'); } catch { return; }

  const lines = content.split('\n');
  const matches = [];
  lines.forEach((line, idx) => {
    if (/console\.log/.test(line)) {
      matches.push((idx + 1) + ': ' + line.trim());
    }
  });

  if (matches.length > 0) {
    console.error('[Hook] WARNING: console.log found in ' + filePath);
    matches.slice(0, 5).forEach(m => console.error(m));
    console.error('[Hook] Remove console.log before committing');
  }
}

// ── Python: ruff format + lint ───────────────────────────────────

function hasRuffConfig(projectRoot) {
  for (const cfg of RUFF_CONFIGS) {
    if (fs.existsSync(path.join(projectRoot, cfg))) return true;
  }
  try {
    const pyproject = fs.readFileSync(path.join(projectRoot, 'pyproject.toml'), 'utf8');
    if (/\[tool\.ruff/.test(pyproject)) return true;
  } catch {}
  return false;
}

function resolveRuffBin(projectRoot) {
  // Check .venv/bin/ruff first (uv default), then venv/bin/ruff
  for (const venvDir of ['.venv', 'venv']) {
    const bin = path.join(projectRoot, venvDir, 'bin', 'ruff');
    if (fs.existsSync(bin)) return bin;
  }
  // Fallback to uvx
  return null;
}

function formatPyFile(filePath, resolvedPath) {
  const projectRoot = findProjectRoot(path.dirname(resolvedPath), PY_PROJECT_ROOT_MARKERS);
  if (!hasRuffConfig(projectRoot)) return;

  const ruffBin = resolveRuffBin(projectRoot);

  if (ruffBin) {
    // Use project-local ruff
    try {
      execFileSync(ruffBin, ['check', '--fix', '--quiet', resolvedPath], {
        cwd: projectRoot, stdio: ['pipe', 'pipe', 'pipe'], timeout: 15000
      });
    } catch {}
    try {
      execFileSync(ruffBin, ['format', '--quiet', resolvedPath], {
        cwd: projectRoot, stdio: ['pipe', 'pipe', 'pipe'], timeout: 15000
      });
    } catch {}
  } else {
    // Fallback to uvx ruff
    try {
      execFileSync('uvx', ['ruff', 'check', '--fix', '--quiet', resolvedPath], {
        cwd: projectRoot, stdio: ['pipe', 'pipe', 'pipe'], timeout: 30000
      });
    } catch (err) {
      if (err.code === 'ENOENT') {
        console.error('[Hook] WARNING: uvx not found — ruff skipped for ' + path.basename(filePath));
        return;
      }
    }
    try {
      execFileSync('uvx', ['ruff', 'format', '--quiet', resolvedPath], {
        cwd: projectRoot, stdio: ['pipe', 'pipe', 'pipe'], timeout: 30000
      });
    } catch (err) {
      if (err.code === 'ENOENT') return;
    }
  }
}

// ── Python: print() check ────────────────────────────────────────

function checkPrintStatements(filePath) {
  let content;
  try { content = fs.readFileSync(filePath, 'utf8'); } catch { return; }

  const lines = content.split('\n');
  const matches = [];
  let inMainBlock = false;
  lines.forEach((line, idx) => {
    const trimmed = line.trimStart();
    // Track __main__ blocks — print() is idiomatic there
    if (/^if\s+__name__\s*==\s*['"]__main__['"]/.test(trimmed)) {
      inMainBlock = true;
      return;
    }
    // Exit __main__ block when indentation returns to top level (non-empty, non-indented)
    if (inMainBlock && trimmed.length > 0 && line[0] !== ' ' && line[0] !== '\t' && !trimmed.startsWith('#')) {
      inMainBlock = false;
    }
    if (inMainBlock) return;
    // Skip comments (basic heuristic)
    if (trimmed.startsWith('#')) return;
    if (/(?<![.\w])print\s*\(/.test(trimmed)) {
      matches.push((idx + 1) + ': ' + trimmed);
    }
  });

  if (matches.length > 0) {
    console.error('[Hook] WARNING: print() found in ' + filePath);
    matches.slice(0, 5).forEach(m => console.error(m));
    console.error('[Hook] Remove print() before committing');
  }
}

// ── Run hook against parsed input ─────────────────────────────────

function runHook(input) {
  // v8 Bug 1 fallback: direct-Claude-edit scope drift advisory
  const drift = checkScopeDrift(input);
  if (drift) {
    console.error(`[Hook] §1.8 scope drift (${drift.tool}): ${drift.relPath} not in step ${drift.step} expected_files`);
  }

  // Existing language-specific format / typecheck / debug-print checks
  const filePath = input.tool_input && input.tool_input.file_path;
  if (filePath && /\.(ts|tsx|js|jsx)$/.test(filePath)) {
    const resolvedPath = path.resolve(filePath);
    try { formatJsFile(filePath, resolvedPath); } catch {}
    try { typecheckFile(filePath, resolvedPath); } catch {}
    try { checkConsoleLogs(filePath); } catch {}
  } else if (filePath && /\.py$/.test(filePath)) {
    const resolvedPath = path.resolve(filePath);
    try { formatPyFile(filePath, resolvedPath); } catch {}
    try { checkPrintStatements(filePath); } catch {}
  }
}

// ── Self-test ─────────────────────────────────────────────────────

function runSelfTest() {
  let pass = 0, fail = 0;
  const check = (name, fn) => {
    try { fn(); console.log(`  ✓ ${name}`); pass++; }
    catch (e) { console.error(`  ✗ ${name}: ${e.message}`); fail++; }
  };

  console.log('[self-test] post-edit-combined.js');

  const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'post-edit-test-'));
  const REPO_RAW = path.join(TMP, 'repo');
  fs.mkdirSync(path.join(REPO_RAW, 'auth'), { recursive: true });

  // macOS: /tmp -> /private/tmp symlink. git -C ... rev-parse returns the
  // canonical (/private) form, but mkdtemp gives the symlinked form. Use
  // realpath so hash, target_root, and live worktreeRoot all agree.
  const REPO = fs.realpathSync(REPO_RAW);

  try {
    execSync(`git -C "${REPO}" init -q`);
    execSync(`git -C "${REPO}" config user.email t@t`);
    execSync(`git -C "${REPO}" config user.name t`);
    fs.writeFileSync(path.join(REPO, 'auth', 'login.py'), 'def login(): pass\n');
    fs.writeFileSync(path.join(REPO, 'auth', 'middleware.py'), 'def mw(): pass\n');
    fs.writeFileSync(path.join(REPO, 'README'), 'init\n');
    execSync(`git -C "${REPO}" add . && git -C "${REPO}" commit -q -m init`);

    const wid = crypto.createHash('sha256').update(REPO).digest('hex').slice(0, 12);
    const stateDir = path.join(os.homedir(), '.bdc/state');
    fs.mkdirSync(stateDir, { recursive: true });
    const stateFile = path.join(stateDir, `step-${wid}.json`);

    // Backup any existing real packet so the test doesn't clobber active state
    let backup = null;
    if (fs.existsSync(stateFile)) backup = fs.readFileSync(stateFile, 'utf8');

    try {
      // Active packet: only auth/login.py is in scope
      const writeActive = () => fs.writeFileSync(stateFile, JSON.stringify({
        schema_version: 1, plan_file: 'test.md', step: 'F001.S1',
        target_root: REPO, worktree_id: wid,
        expected_files: ['auth/login.py'],
        started_at: Date.now() / 1000,
      }));
      writeActive();

      check('Edit on expected file → no drift', () => {
        const d = checkScopeDrift({
          tool_name: 'Edit',
          tool_input: { file_path: path.join(REPO, 'auth/login.py') }
        });
        if (d !== null) throw new Error('expected null, got ' + JSON.stringify(d));
      });

      check('Edit on out-of-scope file → drift detected', () => {
        const d = checkScopeDrift({
          tool_name: 'Edit',
          tool_input: { file_path: path.join(REPO, 'auth/middleware.py') }
        });
        if (!d || d.relPath !== 'auth/middleware.py')
          throw new Error('expected drift on auth/middleware.py, got ' + JSON.stringify(d));
      });

      check('Write on out-of-scope file → drift detected', () => {
        const d = checkScopeDrift({
          tool_name: 'Write',
          tool_input: { file_path: path.join(REPO, 'auth/middleware.py') }
        });
        if (!d) throw new Error('Write must trigger drift check');
      });

      check('MultiEdit on out-of-scope file → drift detected (v8 Bug 4)', () => {
        const d = checkScopeDrift({
          tool_name: 'MultiEdit',
          tool_input: { file_path: path.join(REPO, 'auth/middleware.py') }
        });
        if (!d) throw new Error('MultiEdit must trigger drift check');
      });

      check('Bash tool → drift check skipped', () => {
        const d = checkScopeDrift({
          tool_name: 'Bash',
          tool_input: { command: 'echo hi' }
        });
        if (d !== null) throw new Error('Bash must not trigger drift');
      });

      check('No file_path → drift check skipped', () => {
        const d = checkScopeDrift({ tool_name: 'Edit', tool_input: {} });
        if (d !== null) throw new Error('missing file_path must skip');
      });

      check('TTL expired (>2h) → no drift', () => {
        fs.writeFileSync(stateFile, JSON.stringify({
          schema_version: 1, step: 'F001.S1',
          target_root: REPO, worktree_id: wid,
          expected_files: ['auth/login.py'],
          started_at: (Date.now() / 1000) - 8000,
        }));
        const d = checkScopeDrift({
          tool_name: 'Edit',
          tool_input: { file_path: path.join(REPO, 'auth/middleware.py') }
        });
        if (d !== null) throw new Error('expired packet must skip drift');
      });

      check('No state file → drift check skipped (no active step)', () => {
        fs.unlinkSync(stateFile);
        const d = checkScopeDrift({
          tool_name: 'Edit',
          tool_input: { file_path: path.join(REPO, 'auth/middleware.py') }
        });
        if (d !== null) throw new Error('no packet must skip');
      });

      check('Empty expected_files → drift check skipped', () => {
        fs.writeFileSync(stateFile, JSON.stringify({
          schema_version: 1, step: 'F001.S1',
          target_root: REPO, worktree_id: wid,
          expected_files: [], started_at: Date.now() / 1000,
        }));
        const d = checkScopeDrift({
          tool_name: 'Edit',
          tool_input: { file_path: path.join(REPO, 'auth/middleware.py') }
        });
        if (d !== null) throw new Error('empty expected_files must skip');
      });
    } finally {
      // Restore real state file (if any) to leave the user's session untouched
      if (backup !== null) fs.writeFileSync(stateFile, backup);
      else if (fs.existsSync(stateFile)) fs.unlinkSync(stateFile);
    }
  } finally {
    fs.rmSync(TMP, { recursive: true, force: true });
  }

  if (fail === 0) {
    console.log(`[self-test] all ${pass} cases passed`);
    return 0;
  }
  console.error(`[self-test] ${fail} of ${pass + fail} cases failed`);
  return 1;
}

// ── Entry point ──────────────────────────────────────────────────

if (process.argv[2] === '--self-test') {
  process.exit(runSelfTest());
}

let data = '';
process.stdin.setEncoding('utf8');

process.stdin.on('data', chunk => {
  if (data.length < MAX_STDIN) {
    const remaining = MAX_STDIN - data.length;
    data += chunk.substring(0, remaining);
  }
});

process.stdin.on('end', () => {
  try {
    const input = JSON.parse(data);
    runHook(input);
  } catch {
    // Invalid input — pass through
  }

  process.stdout.write(data);
  process.exit(0);
});
