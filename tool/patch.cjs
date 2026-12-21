#!/usr/bin/env node
const { spawnSync } = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const manifestPath = path.join(root, 'patch-manifest.json');

function fail(message) {
  console.error(`[patch-guard] FAIL: ${message}`);
  process.exit(1);
}

function info(message) {
  console.log(`[patch-guard] ${message}`);
}

function readJson(file) {
  return JSON.parse(fs.readFileSync(file, 'utf8'));
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function run(command, args, options = {}) {
  return spawnSync(command, args, {
    cwd: root,
    encoding: 'utf8',
    maxBuffer: 128 * 1024 * 1024,
    ...options,
  });
}

function git(args, options = {}) {
  const result = run('git', args, options);
  if (!options.allowFail && result.status !== 0) {
    fail(`git ${args.join(' ')} 失败: ${(result.stderr || result.stdout || '').trim()}`);
  }
  return result;
}

function parsePatchFiles(patch) {
  const files = new Set();
  for (const line of patch.split(/\r?\n/)) {
    const match = /^diff --git a\/(.+?) b\/(.+)$/.exec(line);
    if (match) {
      files.add(match[2]);
    }
  }
  return [...files].sort();
}

function isAllowed(file, manifest) {
  if (
    manifest.forbidden.some(
      (prefix) => file === prefix || file.startsWith(prefix),
    )
  ) {
    return false;
  }
  return manifest.sourceRoots.some((prefix) => file.startsWith(prefix));
}

function verify() {
  const manifest = readJson(manifestPath);
  const patchPath = path.join(root, manifest.patch);
  if (!fs.existsSync(patchPath)) {
    fail(`缺少补丁文件 ${manifest.patch}`);
  }
  const patch = fs.readFileSync(patchPath, 'utf8');
  const files = parsePatchFiles(patch);
  if (!files.length) {
    fail('补丁中没有任何文件变更');
  }
  const manifestFiles = [...manifest.files].sort();
  const missing = manifestFiles.filter((file) => !files.includes(file));
  const extra = files.filter((file) => !manifestFiles.includes(file));
  if (missing.length || extra.length) {
    fail(
      `patch-manifest.json 与补丁文件列表不一致：清单多出 [${missing.join(', ')}]，补丁多出 [${extra.join(', ')}]`,
    );
  }
  const forbidden = files.filter((file) => !isAllowed(file, manifest));
  if (forbidden.length) {
    fail(`补丁包含非源码路径：${forbidden.join(', ')}`);
  }
  for (const feature of manifest.features) {
    if (!feature.id || !feature.title) {
      fail('功能项缺少 id 或 title');
    }
    if (!Array.isArray(feature.markers) || !feature.markers.length) {
      fail(`功能「${feature.title}」没有任何标记`);
    }
    for (const marker of feature.markers) {
      if (!files.includes(marker.file)) {
        fail(`功能「${feature.title}」的标记文件未包含在补丁中：${marker.file}`);
      }
      const target = path.join(root, marker.file);
      if (!fs.existsSync(target)) {
        fail(`功能「${feature.title}」的标记文件不在工作区：${marker.file}`);
      }
      const content = fs.readFileSync(target, 'utf8');
      if (!content.includes(marker.text)) {
        fail(
          `功能「${feature.title}」缺少标记：${marker.file} :: ${marker.text}`,
        );
      }
    }
  }
  const covered = new Set();
  for (const feature of manifest.features) {
    for (const marker of feature.markers) {
      covered.add(marker.file);
    }
  }
  const uncovered = files.filter((file) => !covered.has(file));
  if (uncovered.length) {
    fail(
      `以下补丁文件未登记任何功能标记，请在 patch-manifest.json 的 features 中补充：${uncovered.join(', ')}`,
    );
  }
  const reverse = git(['apply', '--check', '-R', '-p1', '--', manifest.patch], {
    allowFail: true,
  });
  if (reverse.status !== 0) {
    fail(
      `补丁无法反向应用（工作区与补丁不一致，请先运行 node tool/patch.cjs generate）：${(reverse.stderr || '').trim()}`,
    );
  }
  const markerCount = manifest.features.reduce(
    (total, feature) => total + feature.markers.length,
    0,
  );
  info(
    `verify 通过：${files.length} 个文件，${manifest.features.length} 项功能，${markerCount} 个标记，补丁与清单一致且已应用`,
  );
  return files;
}

function generate() {
  const manifest = readJson(manifestPath);
  const untracked = git(['ls-files', '--others', '--exclude-standard'])
    .stdout.split(/\r?\n/)
    .filter(Boolean)
    .filter((file) => isAllowed(file, manifest));
  if (untracked.length) {
    git(['add', '-N', '--', ...untracked]);
  }
  try {
    const diff = git([
      'diff',
      '--no-color',
      '--no-ext-diff',
      '--',
      ...manifest.sourceRoots,
    ]).stdout;
    if (!diff.trim()) {
      fail('没有可写入补丁的源码改动');
    }
    fs.writeFileSync(path.join(root, manifest.patch), diff, 'utf8');
    const previousCount = manifest.files.length;
    const files = parsePatchFiles(diff);
    manifest.files = files;
    fs.writeFileSync(
      manifestPath,
      `${JSON.stringify(manifest, null, 2)}\n`,
      'utf8',
    );
    info(
      `已生成 ${manifest.patch}：${files.length} 个文件（原清单 ${previousCount} 个）`,
    );
  } finally {
    if (untracked.length) {
      git(['reset', '-q', '--', ...untracked], { allowFail: true });
    }
  }
  verify();
}

function fingerprint() {
  const manifest = readJson(manifestPath);
  const patchPath = path.join(root, manifest.patch);
  if (!fs.existsSync(patchPath)) {
    fail(`缺少补丁文件 ${manifest.patch}`);
  }
  const patch = fs.readFileSync(patchPath);
  const files = parsePatchFiles(patch.toString('utf8'));
  const sha256 = crypto.createHash('sha256').update(patch).digest('hex');
  console.log(`files=${files.length} sha256=${sha256}`);
}

function getRemoteInfo() {
  const url = git(['remote', 'get-url', 'origin']).stdout.trim();
  const match = /github\.com[:/]([^/]+)\/(.+?)(?:\.git)?$/.exec(url);
  if (!match) {
    fail(`无法从 origin 解析 GitHub 仓库：${url}`);
  }
  return { owner: match[1], repo: match[2] };
}

function readGithubToken() {
  if (process.env.GITHUB_TOKEN && process.env.GITHUB_TOKEN.trim()) {
    return process.env.GITHUB_TOKEN.trim();
  }
  if (process.env.GH_TOKEN && process.env.GH_TOKEN.trim()) {
    return process.env.GH_TOKEN.trim();
  }
  const result = run('git', ['credential', 'fill'], {
    input: 'protocol=https\nhost=github.com\n\n',
  });
  if (result.status === 0) {
    for (const line of (result.stdout || '').split(/\r?\n/)) {
      if (line.startsWith('password=') && line.length > 'password='.length) {
        return line.slice('password='.length);
      }
    }
  }
  fail('未找到 GitHub Token（请先 git credential 登录或设置 GITHUB_TOKEN）');
}

async function ghApi(token, method, apiPath, body) {
  const response = await fetch(`https://api.github.com${apiPath}`, {
    method,
    headers: {
      Authorization: `Bearer ${token}`,
      Accept: 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      ...(body ? { 'Content-Type': 'application/json' } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(30000),
  });
  const text = await response.text();
  if (!response.ok) {
    fail(
      `GitHub API ${method} ${apiPath} 失败: ${response.status} ${text.slice(0, 200)}`,
    );
  }
  return text ? JSON.parse(text) : null;
}

async function waitForRun(token, owner, repo, branch, afterMs, timeoutMinutes) {
  const deadline = Date.now() + timeoutMinutes * 60 * 1000;
  const runPath = `/repos/${owner}/${repo}/actions/workflows/build-android-apk.yaml/runs?branch=${encodeURIComponent(branch)}&event=workflow_dispatch&per_page=10`;
  let run = null;
  while (!run && Date.now() < deadline) {
    const data = await ghApi(token, 'GET', runPath);
    run = (data.workflow_runs || []).find(
      (item) => Date.parse(item.created_at) >= afterMs - 5000,
    );
    if (!run) {
      await sleep(10000);
    }
  }
  if (!run) {
    fail('等待工作流启动超时，请到 GitHub Actions 页面确认');
  }
  info(`工作流已启动：${run.html_url}`);
  while (run.status !== 'completed' && Date.now() < deadline) {
    await sleep(15000);
    run = await ghApi(token, 'GET', `/repos/${owner}/${repo}/actions/runs/${run.id}`);
  }
  if (run.status !== 'completed') {
    fail(`工作流仍在运行（${run.status}），请稍后查看：${run.html_url}`);
  }
  if (run.conclusion !== 'success') {
    fail(`工作流失败（${run.conclusion}）：${run.html_url}`);
  }
  info(`工作流成功：${run.html_url}`);
  return run;
}

async function release(flags) {
  generate();
  const manifest = readJson(manifestPath);
  git(['add', '--', manifest.patch, 'patch-manifest.json']);
  const staged = git(['diff', '--cached', '--name-only'])
    .stdout.split(/\r?\n/)
    .filter(Boolean);
  if (staged.length) {
    if (!flags.message) {
      fail('存在已暂存改动，请通过 --message 指定提交说明');
    }
    git(['commit', '-m', String(flags.message)]);
  } else {
    info('没有需要提交的改动');
  }
  const branch =
    flags.branch ||
    git(['rev-parse', '--abbrev-ref', 'HEAD']).stdout.trim();
  git(['push', 'origin', `HEAD:${branch}`]);
  const head = git(['rev-parse', 'HEAD']).stdout.trim();
  const remote = git(['ls-remote', 'origin', `refs/heads/${branch}`]).stdout
    .trim()
    .split(/\s+/)[0];
  if (remote !== head) {
    fail(`远程 ${branch} (${remote}) 与本地 HEAD (${head}) 不一致，已中止发布`);
  }
  info(`已推送并确认远程 ${branch} 指向 ${head.slice(0, 12)}（补丁提交已在远程）`);
  if (flags['no-dispatch'] || !flags.version) {
    info('未指定 --version 或已禁用分发，跳过触发构建');
    return;
  }
  const { owner, repo } = getRemoteInfo();
  const token = readGithubToken();
  const before = Date.now();
  await ghApi(
    token,
    'POST',
    `/repos/${owner}/${repo}/actions/workflows/build-android-apk.yaml/dispatches`,
    {
      ref: branch,
      inputs: {
        version_override: String(flags.version),
        create_release: 'true',
      },
    },
  );
  info(`已触发 ${owner}/${repo} 的构建部署：${flags.version}`);
  await waitForRun(
    token,
    owner,
    repo,
    branch,
    before,
    flags.timeout ? Number(flags.timeout) : 45,
  );
}

function parseArgs(argv) {
  const command = argv[0];
  const flags = {};
  for (let i = 1; i < argv.length; i += 1) {
    const arg = argv[i];
    if (!arg.startsWith('--')) {
      continue;
    }
    const key = arg.slice(2);
    const next = argv[i + 1];
    if (next && !next.startsWith('--')) {
      flags[key] = next;
      i += 1;
    } else {
      flags[key] = true;
    }
  }
  return { command, flags };
}

async function main() {
  const { command, flags } = parseArgs(process.argv.slice(2));
  if (command === 'generate') {
    generate();
    return;
  }
  if (command === 'verify') {
    verify();
    return;
  }
  if (command === 'fingerprint') {
    fingerprint();
    return;
  }
  if (command === 'release') {
    await release(flags);
    return;
  }
  fail('用法：node tool/patch.cjs <generate|verify|fingerprint|release>');
}

main().catch((error) => {
  fail(error && error.message ? error.message : String(error));
});
