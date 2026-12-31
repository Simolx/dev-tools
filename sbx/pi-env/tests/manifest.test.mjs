import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const root = process.cwd();
const read = (rel) => fs.readFileSync(path.join(root, rel), 'utf8');
const manifest = read('sbx/pi-env/pi-env.yaml');
const installAgent = read('sbx/pi-env/hooks/install-agent.sh');
const installSystem = read('sbx/pi-env/hooks/install-system.sh');
const testingSkill = read('sbx/pi-env/skills/testing/SKILL.md');

function policyAllow(section) {
  const start = manifest.indexOf(`${section}:`);
  assert.notEqual(start, -1, `missing ${section} section`);
  const after = manifest.slice(start, start + 1600);
  const allowIndex = after.indexOf('allow:');
  assert.notEqual(allowIndex, -1, `missing allow under ${section}`);
  return after.slice(allowIndex, after.indexOf('runtime:', allowIndex + 1) === -1
    ? undefined
    : after.indexOf('runtime:', allowIndex + 1));
}

test('manifest version is 0.3.0 and network allow lists include herdr only at install', () => {
  assert.match(manifest, /^version: "0\.3\.0"$/m);
  assert.match(manifest, /install:\s*\n\s*allow:/);
  const install = policyAllow('install');
  assert.match(install, /releases\.herdr\.dev:443/);
  const runtimeStart = manifest.indexOf('runtime:');
  const runtimeEnd = manifest.indexOf('  - type:', runtimeStart);
  const runtime = manifest.slice(runtimeStart, runtimeEnd === -1 ? undefined : runtimeEnd);
  assert.doesNotMatch(runtime, /releases\.herdr\.dev/);
  assert.doesNotMatch(manifest, /["']?\*\*["']?/);
  assert.doesNotMatch(manifest, /bun\.sh/);
});

test('manifest AGENTS.md rules use uv and contain no Poetry workflow', () => {
  for (const snippet of [
    'uv sync',
    'uv add <package>',
    'uv run <command>',
    'uv venv',
    'uv init',
    'uvx migrate-to-uv',
    '[tool.poetry]',
    'pipx install <tool>',
    'UV_PYTHON=3.15.3',
    '/skill:setup-matt-pocock-skills',
  ]) {
    assert.ok(manifest.includes(snippet), `missing rule snippet: ${snippet}`);
  }
  for (const forbidden of [
    'poetry add',
    'poetry install',
    'poetry run',
    'poetry init',
    'poetry env',
    'poetry python',
    'poetry shell',
  ]) {
    assert.ok(!manifest.includes(forbidden), `manifest must not require: ${forbidden}`);
  }
});

test('install hooks install uv 0.14.0, Python 3.15.3 and herdr-core 0.1.23 without Poetry', () => {
  assert.match(installAgent, /pipx install --force uv==0\.14\.0/);
  assert.match(installAgent, /uv python install 3\.15\.3/);
  assert.match(installAgent, /export UV_PYTHON=3\.15\.3/);
  assert.match(installAgent, /export PIP_REQUIRE_VIRTUALENV=true/);
  assert.match(installAgent, /HC_VERSION=0\.1\.23/);
  assert.match(installAgent, /releases\.herdr\.dev\/core\/install\.sh/);
  assert.match(installAgent, /\/usr\/local\/bin\/hc/);
  assert.match(installAgent, /sh "\$rustup_init" -y --profile minimal --default-toolchain 1\.100\.1/);
  assert.match(installAgent, /API_KEY_ENV_NAME=\$/);
  assert.match(installAgent, /KEY_EXPORT="export \$API_KEY_ENV_NAME=/);
  assert.match(installAgent, /npm install -g --no-audit --no-fund bun@1\.5\.0/);
  assert.match(installAgent, /expected bun 1\.5\.0/);
  assert.match(installAgent, /bun install --frozen-lockfile --production/);
  assert.match(installAgent, /pstack\/poteto-mode-tools/);
  assert.match(read('sbx/pi-env/hooks/config-lib.mjs'), /git:github\.com\/michael-denyer\/pstack-claude@v1\.0\.4/);
  assert.match(read('sbx/pi-env/hooks/config-lib.mjs'), /version: '0\.3\.0'/);
  assert.doesNotMatch(installAgent, /rustup_init" -s --/);
  for (const file of [installAgent, installSystem, testingSkill]) {
    assert.doesNotMatch(file, /poetry|POETRY_/i);
  }
  assert.match(testingSkill, /uv run pytest/);
});

test('supporting docs and cleanup command exist', () => {
  const herdr = read('docs/pi-sbx/herdr.md');
  assert.match(herdr, /herdr-core 0\.1\.23/);
  assert.match(herdr, /hc machine add/);
  assert.match(herdr, /cleanup/);
  const cli = read('scripts/sbx/pi-sbx.sh');
  assert.match(cli, /cmd_cleanup\(\)/);
  assert.match(cli, /herdr-core 0\.1\.23/);
  assert.match(cli, /uv 0\.14\.0/);
  assert.match(cli, /UV_PYTHON/);
  assert.doesNotMatch(cli, /poetry/i);
});

test('docs in docs/pi-sbx prescribe uv instead of Poetry workflow commands', () => {
  const dir = path.join(root, 'docs/pi-sbx');
  const forbidden = /poetry (add|install|run|config|env|python|init|shell|self)|POETRY_VIRTUALENVS/i;
  for (const name of fs.readdirSync(dir).filter((file) => file.endsWith('.md'))) {
    assert.doesNotMatch(fs.readFileSync(path.join(dir, name), 'utf8'), forbidden, `${name} prescribes Poetry`);
  }
});

test('mattpocock stable 27 skills are vendored with collision renames and attribution', () => {
  const skillsDir = path.join(root, 'sbx/pi-env/skills');
  const dirs = fs.readdirSync(skillsDir, { withFileTypes: true }).filter((e) => e.isDirectory()).map((e) => e.name).sort();
  const names = [];
  for (const dir of dirs) {
    const file = path.join(skillsDir, dir, 'SKILL.md');
    assert.ok(fs.existsSync(file), `missing SKILL.md in ${dir}`);
    const text = fs.readFileSync(file, 'utf8');
    const match = /^---[\s\S]*?^name:\s*([^\n]+)/m.exec(text);
    assert.ok(match, `missing frontmatter name in ${dir}`);
    names.push(match[1].trim());
  }
  const expectedMatt = [
    'ask-matt', 'matt-code-review', 'codebase-design', 'diagnosing-bugs', 'domain-modeling',
    'grill-with-docs', 'implement', 'implement-spec', 'improve-codebase-architecture', 'pr',
    'prototype', 'research', 'retro', 'setup-matt-pocock-skills', 'matt-tdd', 'to-spec',
    'to-tickets', 'triage', 'wayfinder', 'wizard', 'grill-me', 'grilling', 'handoff',
    'matt-teach', 'to-questionnaire', 'wait-what', 'writing-for-agents',
  ];
  const expected = [...expectedMatt, 'code-review', 'open-code-review', 'solution-design', 'testing'].sort();
  assert.deepEqual(names.sort(), expected);
  assert.equal(new Set(names).size, names.length);
  assert.ok(!dirs.includes('tdd'));
  assert.ok(!dirs.includes('teach'));
  const license = fs.readFileSync(path.join(skillsDir, 'mattpocock-skills-LICENSE.txt'), 'utf8');
  assert.match(license, /558baad362af1352fb24c7998d758ba15ed8d581/);
  assert.match(license, /MIT License/);
  const askMatt = fs.readFileSync(path.join(skillsDir, 'ask-matt/SKILL.md'), 'utf8');
  assert.match(askMatt, /\/matt-tdd/);
  assert.match(askMatt, /\/matt-code-review/);
  assert.match(askMatt, /\/matt-teach/);
  assert.doesNotMatch(askMatt, /\/code-review\b/);
});

test('docs describe pi-env 0.3.0 pstack/mattpocock defaults and dependencies', () => {
  const caps = read('docs/pi-sbx/capabilities.md');
  assert.match(caps, /pstack-claude/);
  assert.match(caps, /mattpocock/);
  assert.match(caps, /Bun `1\.5\.0`|Bun 1\.5\.0/);
  assert.match(caps, /matt-code-review/);
  const globalConfig = read('docs/pi-sbx/global-config.md');
  assert.match(globalConfig, /\/skill:setup-matt-pocock-skills/);
  assert.match(globalConfig, /pstack-models\.md/);
  const models = read('docs/pi-sbx/models.md');
  assert.match(models, /pstack-models\.md/);
  assert.match(models, /pi models:/);
  const readme = read('docs/pi-sbx/README.md');
  assert.match(readme, /0\.3\.0/);
  assert.match(readme, /pstack-claude/);
  assert.match(read('AGENTS.md'), /0\.3\.0/);
  assert.match(read('sbx/pi-env/README.md'), /pstack-claude/);
});
