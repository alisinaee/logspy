#!/usr/bin/env node
// Free GitHub Actions auto-fix script using a free-tier LLM API
// (`GEMINI_API_KEY` from Google AI Studio, or `AUTOFIX_API_KEY` for any
// OpenAI-compatible free tier such as Groq/OpenRouter). GitHub Models was
// retired on July 30, 2026. Zero external dependencies (Node 22+).

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const GEMINI_ENDPOINT = 'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions';
const DEFAULT_GROQ_ENDPOINT = 'https://api.groq.com/openai/v1/chat/completions';
const MAX_FILE_BYTES = 40 * 1024;
const MAX_FILES_IN_PROMPT = 6;
const MAX_TOTAL_CONTEXT_BYTES = 120 * 1024;

export function resolveProviderConfig(env = process.env) {
  const overrideModel = env.AUTOFIX_MODEL?.trim();
  const geminiKey = env.GEMINI_API_KEY?.trim();
  if (geminiKey) {
    return {
      provider: 'Google Gemini (free tier)',
      endpoint: GEMINI_ENDPOINT,
      apiKey: geminiKey,
      models: overrideModel ? [overrideModel] : ['gemini-2.5-flash', 'gemini-2.5-flash-lite'],
    };
  }
  const genericKey = env.AUTOFIX_API_KEY?.trim();
  if (genericKey) {
    return {
      provider: 'OpenAI-compatible',
      endpoint: env.AUTOFIX_BASE_URL?.trim() || DEFAULT_GROQ_ENDPOINT,
      apiKey: genericKey,
      models: overrideModel ? [overrideModel] : ['llama-3.3-70b-versatile'],
    };
  }
  return null;
}

const FORBIDDEN_PREFIXES = ['.github/workflows/', '.github/scripts/', '.git/'];
const FORBIDDEN_BASENAMES = new Set(['.env', '.env.local', '.env.production']);
const BINARY_EXTS = new Set([
  '.png', '.jpg', '.jpeg', '.webp', '.gif', '.ico', '.pdf', '.zip',
  '.tar', '.gz', '.mp4', '.woff', '.woff2', '.ttf', '.db', '.sqlite',
]);

export function isSafeRepoPath(relPath, repoRoot = process.cwd()) {
  if (typeof relPath !== 'string' || !relPath.trim()) return false;
  const normalized = path.posix.normalize(relPath.replace(/\\/g, '/').replace(/^\.\//, ''));
  if (
    !normalized ||
    normalized.startsWith('/') ||
    normalized.startsWith('..') ||
    normalized.includes('/../') ||
    normalized.includes('\0')
  ) {
    return false;
  }
  const resolvedRoot = path.resolve(repoRoot);
  const resolvedTarget = path.resolve(resolvedRoot, normalized);
  if (!resolvedTarget.startsWith(resolvedRoot + path.sep)) return false;
  for (const prefix of FORBIDDEN_PREFIXES) {
    if (normalized.startsWith(prefix)) return false;
  }
  const base = path.posix.basename(normalized);
  if (FORBIDDEN_BASENAMES.has(base)) return false;
  const ext = path.posix.extname(normalized).toLowerCase();
  if (BINARY_EXTS.has(ext)) return false;
  return true;
}

export function extractCandidatePaths(text, repoRoot = process.cwd()) {
  const regex = /(?:^|[\s`"'(\[])((?:server|packages|sdks|demo|tool|docs)\/[A-Za-z0-9._/-]+\.[A-Za-z0-9]+)(?::\d+(?::\d+)?)?/gm;
  const seen = new Set();
  const out = [];
  let match;
  while ((match = regex.exec(text ?? '')) !== null) {
    const raw = match[1].replace(/\/+$/, '');
    if (seen.has(raw)) continue;
    seen.add(raw);
    if (!isSafeRepoPath(raw, repoRoot)) continue;
    const full = path.resolve(repoRoot, raw);
    if (fs.existsSync(full) && fs.statSync(full).isFile()) {
      out.push(raw);
    }
  }
  return out;
}

export function extractJsonObject(raw) {
  if (typeof raw !== 'string') throw new Error('Model response is not a string');
  const trimmed = raw.trim();
  const fence = trimmed.match(/```(?:json)?\s*([\s\S]*?)```/i);
  const candidate = fence ? fence[1].trim() : trimmed;
  try {
    return JSON.parse(candidate);
  } catch {
    const start = candidate.indexOf('{');
    const end = candidate.lastIndexOf('}');
    if (start >= 0 && end > start) {
      return JSON.parse(candidate.slice(start, end + 1));
    }
    throw new Error('Could not parse JSON object from model response');
  }
}

export function applyEdits(edits, repoRoot = process.cwd(), { dryRun = false } = {}) {
  if (!Array.isArray(edits) || edits.length === 0) {
    return { ok: false, error: 'No edits provided', modified: [] };
  }
  const staged = new Map();
  const modified = new Set();

  for (const [idx, edit] of edits.entries()) {
    if (!edit || typeof edit.path !== 'string' || typeof edit.target !== 'string' || typeof edit.replacement !== 'string') {
      return { ok: false, error: `Edit #${idx + 1} is missing path, target, or replacement`, modified: [] };
    }
    const rel = path.posix.normalize(edit.path.replace(/\\/g, '/').replace(/^\.\//, ''));
    if (!isSafeRepoPath(rel, repoRoot)) {
      return { ok: false, error: `Edit #${idx + 1} targets a forbidden or unsafe path: ${edit.path}`, modified: [] };
    }
    const full = path.resolve(repoRoot, rel);
    if (!staged.has(full)) {
      if (!fs.existsSync(full) || !fs.statSync(full).isFile()) {
        return { ok: false, error: `Edit #${idx + 1} file does not exist: ${rel}`, modified: [] };
      }
      const stat = fs.statSync(full);
      if (stat.size > MAX_FILE_BYTES) {
        return { ok: false, error: `Edit #${idx + 1} file exceeds ${MAX_FILE_BYTES} bytes: ${rel}`, modified: [] };
      }
      staged.set(full, fs.readFileSync(full, 'utf8'));
    }
    if (!edit.target) {
      return { ok: false, error: `Edit #${idx + 1} has an empty target`, modified: [] };
    }
    const current = staged.get(full);
    const firstIdx = current.indexOf(edit.target);
    if (firstIdx < 0) {
      return { ok: false, error: `Edit #${idx + 1} target not found in ${rel}`, modified: [] };
    }
    if (current.indexOf(edit.target, firstIdx + 1) >= 0) {
      return { ok: false, error: `Edit #${idx + 1} target appears multiple times in ${rel}`, modified: [] };
    }
    if (edit.target === edit.replacement) {
      return { ok: false, error: `Edit #${idx + 1} is a no-op in ${rel}`, modified: [] };
    }
    const updated = current.slice(0, firstIdx) + edit.replacement + current.slice(firstIdx + edit.target.length);
    staged.set(full, updated);
    modified.add(rel);
  }

  if (!dryRun) {
    for (const [full, content] of staged.entries()) {
      fs.writeFileSync(full, content, 'utf8');
    }
  }
  return { ok: true, error: '', modified: [...modified] };
}

function runCmd(cmd, args, opts = {}) {
  return execFileSync(cmd, args, {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    ...opts,
  });
}

async function ghApi(urlPath, { token, method = 'GET', body } = {}) {
  const res = await fetch(`https://api.github.com${urlPath}`, {
    method,
    headers: {
      Authorization: `Bearer ${token}`,
      Accept: 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      ...(body ? { 'Content-Type': 'application/json' } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  if (!res.ok) {
    throw new Error(`GitHub API ${method} ${urlPath} failed (${res.status}): ${text.slice(0, 300)}`);
  }
  return text ? JSON.parse(text) : null;
}

async function postIssueComment(repo, issueNumber, token, body) {
  await ghApi(`/repos/${repo}/issues/${issueNumber}/comments`, {
    token,
    method: 'POST',
    body: { body },
  });
}

async function callLLM(config, messages) {
  let lastErr = null;
  for (const model of config.models) {
    for (let attempt = 0; attempt < 3; attempt++) {
      const res = await fetch(config.endpoint, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${config.apiKey}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          model,
          messages,
          temperature: 0.1,
          max_tokens: 4000,
        }),
      });
      const rawText = await res.text();
      if (res.status === 429) {
        const retryAfter = Number(res.headers.get('retry-after')) || (2 ** attempt) * 2;
        await new Promise((r) => setTimeout(r, Math.min(retryAfter, 30) * 1000));
        continue;
      }
      if (!res.ok) {
        lastErr = new Error(`${model}: HTTP ${res.status} ${rawText.slice(0, 200)}`);
        break;
      }
      let data;
      try {
        data = JSON.parse(rawText);
      } catch {
        lastErr = new Error(`${model}: invalid JSON response (${rawText.slice(0, 120)})`);
        break;
      }
      const content = data?.choices?.[0]?.message?.content;
      if (content) return { model, content };
      lastErr = new Error(`${model}: empty completion`);
      break;
    }
  }
  throw lastErr ?? new Error(`All ${config.provider} attempts failed`);
}

function collectContextFiles(issueText, repoRoot) {
  const refs = extractCandidatePaths(issueText, repoRoot);
  const files = [];
  let totalBytes = 0;

  const tryAdd = (rel) => {
    if (files.length >= MAX_FILES_IN_PROMPT) return;
    if (files.some((f) => f.path === rel)) return;
    if (!isSafeRepoPath(rel, repoRoot)) return;
    const full = path.resolve(repoRoot, rel);
    if (!fs.existsSync(full) || !fs.statSync(full).isFile()) return;
    const size = fs.statSync(full).size;
    if (size > MAX_FILE_BYTES || totalBytes + size > MAX_TOTAL_CONTEXT_BYTES) return;
    files.push({ path: rel, content: fs.readFileSync(full, 'utf8') });
    totalBytes += size;
  };

  for (const rel of refs) {
    tryAdd(rel);
    // Include adjacent test file if present for Go/TS/JS
    if (rel.startsWith('server/backend/') && rel.endsWith('.go') && !rel.endsWith('_test.go')) {
      tryAdd(rel.replace(/\.go$/, '_test.go'));
    }
  }
  return files;
}

function runVerification(modifiedPaths, repoRoot) {
  const checks = [];
  const hasGo = modifiedPaths.some((p) => p.startsWith('server/backend/') && p.endsWith('.go'));
  const hasPanel = modifiedPaths.some((p) => p.startsWith('server/src/'));
  const hasJsSdk = modifiedPaths.some((p) => p.startsWith('sdks/js/'));
  const hasDart = modifiedPaths.some((p) => p.startsWith('packages/') || p.startsWith('tool/'));

  if (hasDart) {
    return {
      ok: false,
      skipped: true,
      summary: 'Dart/Flutter changes require the Flutter toolchain (not installed in this lightweight auto-fix job).',
    };
  }

  if (hasGo) {
    const backendDir = path.join(repoRoot, 'server/backend');
    const distDir = path.join(backendDir, 'dist');
    const createdDist = !fs.existsSync(distDir);
    try {
      if (createdDist) {
        fs.mkdirSync(distDir, { recursive: true });
        fs.writeFileSync(path.join(distDir, 'index.html'), '<title>LOGSPY</title>\n', 'utf8');
      }
      runCmd('gofmt', ['-w', '.'], { cwd: backendDir });
      runCmd('go', ['vet', './...'], { cwd: backendDir });
      const out = runCmd('go', ['test', '-race', '-count=1', './...'], { cwd: backendDir });
      checks.push(`go vet & go test -race: PASS\n${out.trim().split('\n').slice(-5).join('\n')}`);
    } catch (err) {
      return {
        ok: false,
        skipped: false,
        summary: `Go verification failed:\n${(err.stdout ?? '') + (err.stderr ?? '')}`.slice(0, 2000),
      };
    } finally {
      if (createdDist) fs.rmSync(distDir, { recursive: true, force: true });
    }
  }

  if (hasPanel) {
    const serverDir = path.join(repoRoot, 'server');
    try {
      runCmd('yarn', ['install', '--frozen-lockfile'], { cwd: serverDir });
      runCmd('yarn', ['typecheck'], { cwd: serverDir });
      runCmd('yarn', ['lint'], { cwd: serverDir });
      runCmd('yarn', ['test'], { cwd: serverDir });
      checks.push('server panel (typecheck, lint, test): PASS');
    } catch (err) {
      return {
        ok: false,
        skipped: false,
        summary: `Panel verification failed:\n${(err.stdout ?? '') + (err.stderr ?? '')}`.slice(0, 2000),
      };
    }
  }

  if (hasJsSdk) {
    const jsDir = path.join(repoRoot, 'sdks/js');
    try {
      runCmd('node', ['--test', 'packages/*/test/*.test.ts'], { cwd: jsDir });
      checks.push('sdks/js tests: PASS');
    } catch (err) {
      return {
        ok: false,
        skipped: false,
        summary: `JS SDK verification failed:\n${(err.stdout ?? '') + (err.stderr ?? '')}`.slice(0, 2000),
      };
    }
  }

  return {
    ok: true,
    skipped: false,
    summary: checks.length ? checks.join('\n') : 'No targeted suite matched modified paths.',
  };
}

function runSelfTest() {
  const assert = (cond, msg) => {
    if (!cond) throw new Error(`Self-test failed: ${msg}`);
  };
  assert(resolveProviderConfig({}) === null, 'unconfigured provider returns null');
  const gem = resolveProviderConfig({ GEMINI_API_KEY: 'test-key' });
  assert(gem && gem.endpoint.includes('generativelanguage.googleapis.com') && gem.models[0] === 'gemini-2.5-flash', 'gemini provider');
  const custom = resolveProviderConfig({ AUTOFIX_API_KEY: 'g-key', AUTOFIX_BASE_URL: 'https://example.com/v1/chat/completions', AUTOFIX_MODEL: 'my-model' });
  assert(custom && custom.endpoint === 'https://example.com/v1/chat/completions' && custom.models[0] === 'my-model', 'custom provider');
  assert(isSafeRepoPath('server/backend/admin_system.go', '/repo'), 'safe Go path');
  assert(!isSafeRepoPath('../etc/passwd', '/repo'), 'reject parent traversal');
  assert(!isSafeRepoPath('.github/workflows/ci.yml', '/repo'), 'reject workflow edits');
  assert(!isSafeRepoPath('.github/scripts/auto-fix-issue.mjs', '/repo'), 'reject script edits');
  assert(!isSafeRepoPath('server/.env', '/repo'), 'reject nested .env');
  assert(!isSafeRepoPath('.env', '/repo'), 'reject root .env');

  const parsed = extractJsonObject('Here is the fix:\n```json\n{"canFix":true,"edits":[]}\n```');
  assert(parsed.canFix === true && Array.isArray(parsed.edits), 'fenced JSON extraction');

  const tmpDir = fs.mkdtempSync(path.join(process.env.TMPDIR || '/tmp', 'logspy-autofix-'));
  try {
    fs.mkdirSync(path.join(tmpDir, 'server/backend'), { recursive: true });
    const file = path.join(tmpDir, 'server/backend/demo.go');
    fs.writeFileSync(file, 'package main\nconst dir = "data/log"\n', 'utf8');
    const cands = extractCandidatePaths('See `server/backend/demo.go:2` for details.', tmpDir);
    assert(cands.length === 1 && cands[0] === 'server/backend/demo.go', 'extractCandidatePaths');

    const bad = applyEdits([{ path: '.github/workflows/ci.yml', target: 'a', replacement: 'b' }], tmpDir);
    assert(!bad.ok, 'reject forbidden edit path');

    const dup = applyEdits([{ path: 'server/backend/demo.go', target: 'a', replacement: 'b' }], tmpDir);
    assert(!dup.ok, 'reject non-unique target');

    const good = applyEdits([
      { path: 'server/backend/demo.go', target: 'const dir = "data/log"', replacement: 'const dir = "log"' },
    ], tmpDir);
    assert(good.ok && good.modified.length === 1, 'apply unique surgical edit');
    assert(fs.readFileSync(file, 'utf8').includes('const dir = "log"'), 'edit persisted');
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
  console.log('auto-fix-issue.mjs self-test: PASS');
}

async function main() {
  if (process.argv.includes('--self-test')) {
    runSelfTest();
    return;
  }

  const repo = process.env.GITHUB_REPOSITORY;
  const issueNumber = process.env.ISSUE_NUMBER;
  const token = process.env.GITHUB_TOKEN;
  if (!repo || !issueNumber || !token) {
    throw new Error('GITHUB_REPOSITORY, ISSUE_NUMBER, and GITHUB_TOKEN are required');
  }

  const repoRoot = process.cwd();
  const issue = await ghApi(`/repos/${repo}/issues/${issueNumber}`, { token });
  const issueText = `Title: ${issue.title}\n\n${issue.body ?? ''}`;
  const files = collectContextFiles(issueText, repoRoot);

  if (files.length === 0) {
    await postIssueComment(
      repo,
      issueNumber,
      token,
      '🤖 **Auto-fix skipped:** No referenced repository files (within size/safety limits) were found in this issue description. Mention the exact file path(s) (e.g. `server/backend/admin_system.go`) and re-apply `auto-fix`.',
    );
    return;
  }

  const fileBlocks = files
    .map((f) => `### ${f.path}\n\`\`\`\n${f.content}\n\`\`\``)
    .join('\n\n');

  const messages = [
    {
      role: 'system',
      content: [
        'You are an automated bug-fixing engineer for the LOGSPY repository.',
        'Return ONLY a single strict JSON object matching:',
        '{"canFix":boolean,"summary":"short PR summary","reason":"why if cannot fix","edits":[{"path":"relative/path","target":"exact unique existing snippet","replacement":"new snippet"}]}',
        'Rules:',
        '- Make minimal, surgical edits strictly scoped to the issue.',
        '- Never edit .github/workflows/ or .github/scripts/.',
        '- Every target must match the provided file contents verbatim and uniquely.',
        '- If the issue requires missing files, external setup, or unsafe broad changes, set canFix=false and explain in reason.',
      ].join('\n'),
    },
    {
      role: 'user',
      content: `Issue #${issueNumber}:\n${issueText}\n\nRelevant files:\n\n${fileBlocks}`,
    },
  ];

  const provider = resolveProviderConfig(process.env);
  if (!provider) {
    await postIssueComment(
      repo,
      issueNumber,
      token,
      '🤖 **Auto-fix not configured:** GitHub Models (`models.github.ai`) was retired on July 30, 2026. Add a free `GEMINI_API_KEY` secret (from Google AI Studio) or `AUTOFIX_API_KEY` (+ optional `AUTOFIX_BASE_URL` / `AUTOFIX_MODEL` variables for Groq/OpenRouter) in **Settings → Secrets and variables → Actions**, then re-run the `Auto-fix` workflow.',
    );
    return;
  }

  let modelResult;
  try {
    modelResult = await callLLM(provider, messages);
  } catch (err) {
    await postIssueComment(
      repo,
      issueNumber,
      token,
      `🤖 **Auto-fix unavailable (${provider.provider}):** ${err.message}. Re-run the \`Auto-fix\` workflow later or fix manually.`,
    );
    return;
  }

  let plan;
  try {
    plan = extractJsonObject(modelResult.content);
  } catch (err) {
    await postIssueComment(
      repo,
      issueNumber,
      token,
      `🤖 **Auto-fix skipped (${modelResult.model}):** Could not parse structured patch JSON (${err.message}).`,
    );
    return;
  }

  if (!plan?.canFix) {
    await postIssueComment(
      repo,
      issueNumber,
      token,
      `🤖 **Auto-fix needs human review (${modelResult.model}):** ${plan?.reason || 'Model declined to produce an automated patch.'}`,
    );
    return;
  }

  const applied = applyEdits(plan.edits, repoRoot);
  if (!applied.ok) {
    await postIssueComment(
      repo,
      issueNumber,
      token,
      `🤖 **Auto-fix could not apply patch (${modelResult.model}):** ${applied.error}`,
    );
    return;
  }

  const verify = runVerification(applied.modified, repoRoot);
  if (!verify.ok) {
    // Revert working tree so nothing broken lingers
    runCmd('git', ['checkout', '--', '.'], { cwd: repoRoot });
    await postIssueComment(
      repo,
      issueNumber,
      token,
      `🤖 **Auto-fix did not push a PR (${modelResult.model}):** verification did not pass.\n\n\`\`\`\n${verify.summary}\n\`\`\``,
    );
    return;
  }

  const branch = `autofix/issue-${issueNumber}`;
  runCmd('git', ['checkout', '-B', branch], { cwd: repoRoot });
  runCmd('git', ['add', '-A'], { cwd: repoRoot });
  const commitMsg = `fix: ${plan.summary || `auto-fix issue #${issueNumber}`} (#${issueNumber})`;
  runCmd('git', ['commit', '-m', commitMsg], { cwd: repoRoot });
  runCmd('git', ['push', '--force-with-lease', 'origin', branch], { cwd: repoRoot });

  const prTitle = `fix: ${plan.summary || `auto-fix issue #${issueNumber}`}`;
  const prBody = [
    `Fixes #${issueNumber}`,
    '',
    `Automated Draft PR generated via ${provider.provider} (\`${modelResult.model}\`) from \`.github/workflows/auto-fix.yml\`.`,
    '',
    '### Modified files',
    ...applied.modified.map((f) => `- \`${f}\``),
    '',
    '### Verification',
    '```',
    verify.summary,
    '```',
    '',
    '> Please review carefully before marking ready for review and merging.',
  ].join('\n');

  let prUrl = '';
  try {
    const existing = JSON.parse(
      runCmd('gh', ['pr', 'list', '--head', branch, '--state', 'open', '--json', 'url'], { cwd: repoRoot }),
    );
    if (existing.length > 0) {
      prUrl = existing[0].url;
    } else {
      prUrl = runCmd(
        'gh',
        ['pr', 'create', '--draft', '--base', 'main', '--head', branch, '--title', prTitle, '--body', prBody],
        { cwd: repoRoot },
      ).trim();
    }
  } catch (err) {
    throw new Error(`Branch pushed to ${branch}, but creating PR failed: ${err.message}`);
  }

  await postIssueComment(
    repo,
    issueNumber,
    token,
    `🤖 **Auto-fix opened a Draft PR (${modelResult.model}):** ${prUrl}\n\nVerification passed:\n\`\`\`\n${verify.summary}\n\`\`\``,
  );
  console.log(`Opened Draft PR: ${prUrl}`);
}

const isEntrypoint = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isEntrypoint) {
  main().catch((err) => {
    console.error(err);
    process.exit(1);
  });
}
