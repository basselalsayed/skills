#!/usr/bin/env node
// Checks that every in-scope commit in a range is recorded in the changelog.
//
// Usage:  node check-changelog.mjs <base>..<head>
//         node check-changelog.mjs --self-test
//
// Entry rule (docs/changelog/README.md): one file per branch,
// docs/changelog/<YYYY-MM-DD>-<branch>.md, with a title, a summary of why, and a
// `## Commits` list. Each in-scope commit adds a `- <subject>` line to such a
// file in its own diff. At the head of the range that line is under `## Commits`
// in a file that has a title and a summary. A `fixup!`/`squash!`/`amend!` commit
// needs no line of its own when its target is already listed. A revert's
// subject or the summary names the reverted commit (SHA prefix or subject).
//
// Exempt: merge commits, GitHub squash-merges (committer noreply@github.com,
// subject ending `(#N)`), commits authored by renovate[bot], and commits
// before the activation boundary. The boundary is the `Activation boundary:
// <sha>` line in docs/changelog/README.md when that SHA resolves; otherwise a
// commit is pre-boundary when its tree has no docs/changelog/README.md.
//
// A zero base (`0000…0000..<head>`, a new branch push) and an empty range pass.
// Exit 0 when every commit passes, 1 on any failure, 2 on usage errors.

import { execFileSync } from "node:child_process";
import { mkdtempSync, readdirSync, realpathSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const CHANGELOG_DIR = "docs/changelog";
const README = `${CHANGELOG_DIR}/README.md`;
const BRANCH_FILE = /^docs\/changelog\/\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])-[a-z0-9][a-z0-9._-]*\.md$/;
const SCRIPT_DIR = dirname(fileURLToPath(import.meta.url));
const SKILL_NAME = basename(dirname(SCRIPT_DIR));

function git(cwd, args, { allowFail = false } = {}) {
  try {
    return execFileSync("git", ["-c", "log.showSignature=false", "-c", "core.quotepath=off", ...args], { cwd, encoding: "utf8", maxBuffer: 1 << 30, stdio: ["ignore", "pipe", "pipe"] });
  } catch (err) {
    if (allowFail) return null;
    throw new Error(`git ${args.join(" ")}: ${(err.stderr || err.message).trim()}`);
  }
}

function stripPrefixes(subject) {
  let s = subject.trim();
  for (;;) {
    const m = s.match(/^(?:fixup|squash|amend)!\s*(.*)$/);
    if (!m) return s;
    s = m[1].trim();
  }
}

function listCommits(cwd, range) {
  // %x1f between fields, %x1e between commits; %B last because it may hold anything.
  const fmt = ["%H", "%P", "%an", "%ae", "%ce", "%s", "%B"].join("%x1f") + "%x1e";
  const out = git(cwd, ["log", "--reverse", `--format=${fmt}`, range]);
  return out
    .split("\x1e")
    .map((rec) => rec.replace(/^\n/, ""))
    .filter((rec) => rec.length > 0)
    .map((rec) => {
      const [sha, parents, authorName, authorEmail, committerEmail, subject, body] = rec.split("\x1f");
      return {
        sha,
        parents: parents.split(" ").filter(Boolean),
        authorName,
        authorEmail,
        committerEmail,
        subject,
        body,
      };
    });
}

function boundaryOf(cwd, head) {
  const readme = git(cwd, ["show", `${head}:${README}`], { allowFail: true });
  const m = readme?.match(/^\s*Activation boundary:\s*`?([0-9a-f]{7,40})\b/im);
  if (!m) return null;
  const sha = git(cwd, ["rev-parse", "--verify", "--quiet", `${m[1]}^{commit}`], { allowFail: true });
  if (!sha) {
    console.error(`warning: activation boundary ${m[1]} in ${README} does not resolve; using README presence`);
    return null;
  }
  return sha.trim();
}

function exemption(c, cwd, boundary) {
  if (c.parents.length > 1) return "merge commit";
  if (c.committerEmail === "noreply@github.com" && /\(#\d+\)\s*$/.test(c.subject)) return "GitHub squash-merge";
  if (c.authorName === "renovate[bot]" || /^(\d+\+)?renovate\[bot\]@/.test(c.authorEmail)) return "renovate[bot]";
  if (boundary) {
    const after = git(cwd, ["merge-base", "--is-ancestor", boundary, c.sha], { allowFail: true }) !== null;
    if (!after) return "before activation boundary";
  } else if (git(cwd, ["cat-file", "-e", `${c.sha}:${README}`], { allowFail: true }) === null) {
    return "before activation boundary";
  }
  return null;
}

// Lines `c` adds to branch files, and which files those are.
function addedLines(cwd, c) {
  const args = ["show", "--format=", "--unified=0", "--no-color", "--no-ext-diff", "--src-prefix=a/", "--dst-prefix=b/"];
  if (c.parents.length === 0) args.push("--root");
  const lines = [];
  const paths = new Set();
  let path = null;
  for (const l of git(cwd, [...args, c.sha, "--", CHANGELOG_DIR]).split("\n")) {
    if (l.startsWith("diff --git ")) path = null;
    else if (path === null && l.startsWith("+++ b/")) path = l.slice(6).trim();
    else if (path && BRANCH_FILE.test(path) && l.startsWith("+")) {
      lines.push(l.slice(1).trimEnd());
      paths.add(path);
    }
  }
  return { lines, paths };
}

// Branch files in the tree of `rev` that have the exact line `bullet`.
function filesListing(cwd, rev, bullet) {
  const out = git(cwd, ["grep", "--no-color", "-l", "-F", "-e", bullet, rev, "--", CHANGELOG_DIR], { allowFail: true }) ?? "";
  return out
    .split("\n")
    .map((l) => l.slice(rev.length + 1))
    .filter((p) => BRANCH_FILE.test(p))
    .filter((p) => git(cwd, ["show", `${rev}:${p}`]).split(/\r?\n/).some((l) => l.trimEnd() === bullet));
}

function parseFile(path, text) {
  const lines = text.split(/\r?\n/).map((l) => l.trimEnd());
  const title = lines.findIndex((l) => /^#\s+\S/.test(l));
  const list = lines.findIndex((l) => /^##\s+Commits$/.test(l));
  const commits = [];
  if (list !== -1) {
    for (const l of lines.slice(list + 1)) {
      if (/^#{1,2}\s/.test(l)) break;
      if (l.startsWith("- ")) commits.push(l.slice(2));
    }
  }
  const prose = lines
    .slice(title + 1, list === -1 ? undefined : list)
    .filter((l) => l.trim() && !/^(#{1,6}\s|- (PR|Refs):|<)/.test(l));
  const error =
    title === -1 ? `${path} has no "# <title>"`
    : list === -1 ? `${path} has no "## Commits" list`
    : prose.length === 0 ? `${path} has no summary above "## Commits"`
    : null;
  return { path, summary: prose.join("\n"), commits, error };
}

// Branch files at `head` that the range touches, or that list a fixup's target.
function filesAtHead(cwd, base, head, touched) {
  const changed = git(cwd, ["diff", "--name-only", base, head, "--", CHANGELOG_DIR]).split("\n");
  return [...new Set([...changed, ...touched])]
    .filter((p) => BRANCH_FILE.test(p))
    .map((p) => [p, git(cwd, ["show", `${head}:${p}`], { allowFail: true })])
    .filter(([, text]) => text !== null)
    .map(([p, text]) => parseFile(p, text));
}

function revertTarget(c) {
  const sha = c.body.match(/This reverts commit ([0-9a-f]{7,40})/)?.[1] ?? null;
  const subject =
    c.subject.match(/^Revert\s+"(.*)"\s*$/)?.[1] ?? c.subject.match(/^revert(?:\([^)]*\))?!?:\s*(.*)$/i)?.[1] ?? null;
  return sha || subject ? { sha, subject } : null;
}

function checkCommit(cwd, c, added, files) {
  const subject = stripPrefixes(c.subject);
  const bullet = `- ${subject}`;
  if (!added.lines.includes(bullet) && !added.fixupTargetListed) {
    return `does not add "${bullet}" to a ${CHANGELOG_DIR}/YYYY-MM-DD-<branch>.md file`;
  }
  const listing = files.filter((f) => f.commits.includes(subject));
  if (listing.length === 0) return `"${bullet}" is not under "## Commits" in any branch file at the end of the range`;
  const file = listing.find((f) => !f.error) ?? listing[0];
  if (file.error) return file.error;
  const target = revertTarget({ ...c, subject });
  if (target) {
    // Prefer the reverted commit's real subject to what this subject claims it is.
    if (target.sha) target.subject = git(cwd, ["show", "-s", "--format=%s", target.sha], { allowFail: true })?.trim() || target.subject;
    const text = `${subject}\n${file.summary}`;
    const namesSha = target.sha && (text.match(/\b[0-9a-f]{7,40}\b/g) ?? []).some((h) => target.sha.startsWith(h));
    const namesSubject = target.subject && text.includes(target.subject);
    if (!namesSha && !namesSubject) return `${file.path} does not say what this revert undoes (SHA or subject)`;
  }
  return null;
}

export function checkRange(range, { cwd = process.cwd(), log = console.log } = {}) {
  const i = range?.indexOf("..") ?? -1;
  if (i === -1 || range[i + 2] === "." || i + 2 === range.length) {
    throw new UsageError(`expected <base>..<head>, got "${range ?? ""}"`);
  }
  const base = range.slice(0, i);
  const head = range.slice(i + 2);
  if (/^0+$/.test(base)) {
    log(`check-changelog: base is all zeros, nothing to compare; skipped`);
    return [];
  }
  for (const rev of [base, head].filter(Boolean)) {
    if (!git(cwd, ["rev-parse", "--verify", "--quiet", `${rev}^{commit}`], { allowFail: true })) {
      throw new UsageError(`unknown revision "${rev}"`);
    }
  }
  const commits = listCommits(cwd, range);
  if (commits.length === 0) {
    log(`check-changelog: ${range} is empty; nothing to check`);
    return [];
  }
  const boundary = boundaryOf(cwd, head || "HEAD");
  const errors = [];
  const inScope = [];
  for (const c of commits) {
    const why = exemption(c, cwd, boundary);
    if (why) log(`skip ${c.sha.slice(0, 12)} ${c.subject} (${why})`);
    else {
      const added = addedLines(cwd, c);
      const subject = stripPrefixes(c.subject);
      if (subject !== c.subject.trim()) {
        const listing = filesListing(cwd, c.sha, `- ${subject}`);
        added.fixupTargetListed = listing.length > 0;
        for (const p of listing) added.paths.add(p);
      }
      inScope.push({ c, added });
    }
  }
  const touched = inScope.flatMap(({ added }) => [...added.paths]);
  const files = filesAtHead(cwd, base || "HEAD", head || "HEAD", touched);
  for (const { c, added } of inScope) {
    const short = c.sha.slice(0, 12);
    const err = checkCommit(cwd, c, added, files);
    if (err) errors.push(`${short} ${c.subject}: ${err}`);
    else log(`ok   ${short} ${c.subject}`);
  }
  return errors;
}

class UsageError extends Error {}

function pluginCacheHint() {
  const root = process.env.CLAUDE_PLUGIN_ROOT;
  if (root && SCRIPT_DIR.startsWith(root)) {
    console.error(
      `note: running from the plugin cache. For CI, vendor the skill into the project:\n` +
        `  npx skills add basselalsayed/skills --skill ${SKILL_NAME} -a claude-code`,
    );
  }
}

// Self-test: each fixtures/*.mjs exports `cases`, a list of
// { name, expect: "pass" | "fail", match?, build(repo) => range }.
async function selfTest() {
  const fixturesDir = join(SCRIPT_DIR, "fixtures");
  const { makeRepo } = await import(pathToFileURL(join(fixturesDir, "_repo.mjs")).href);
  let failed = 0;
  let total = 0;
  for (const file of readdirSync(fixturesDir).filter((f) => f.endsWith(".mjs") && !f.startsWith("_")).sort()) {
    const { cases } = await import(pathToFileURL(join(fixturesDir, file)).href);
    for (const tc of cases) {
      total++;
      const dir = mkdtempSync(join(tmpdir(), "check-changelog-"));
      let verdict;
      try {
        const repo = makeRepo(dir);
        const range = tc.build(repo);
        const errors = checkRange(range, { cwd: dir, log: () => {} });
        const got = errors.length === 0 ? "pass" : "fail";
        const matched = !tc.match || errors.some((e) => tc.match.test(e));
        verdict = got === tc.expect && matched ? null : `expected ${tc.expect}${tc.match ? ` ${tc.match}` : ""}, got ${got}: ${errors.join("; ") || "no errors"}`;
      } catch (err) {
        verdict = `threw: ${err.message}`;
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
      const label = `${file.replace(/\.mjs$/, "")}: ${tc.name}`;
      if (verdict) {
        failed++;
        console.log(`FAIL ${label}: ${verdict}`);
      } else {
        console.log(`ok   ${label} (${tc.expect})`);
      }
    }
  }
  console.log(`\n${total - failed}/${total} fixture cases passed`);
  return failed === 0;
}

async function main() {
  const args = process.argv.slice(2);
  if (args.includes("--self-test")) process.exit((await selfTest()) ? 0 : 1);
  pluginCacheHint();
  if (args.length !== 1) {
    console.error("usage: check-changelog.mjs <base>..<head> | --self-test");
    process.exit(2);
  }
  let errors;
  try {
    errors = checkRange(args[0]);
  } catch (err) {
    console.error(`check-changelog: ${err.message}`);
    process.exit(err instanceof UsageError ? 2 : 1);
  }
  if (errors.length > 0) {
    console.error(`\n${errors.length} commit(s) without a valid changelog entry:`);
    for (const e of errors) console.error(`  ${e}`);
    console.error(`\nSee ${README} for the entry rule.`);
    process.exit(1);
  }
  console.log("check-changelog: all in-scope commits have entries");
}

if (process.argv[1] && fileURLToPath(import.meta.url) === realpathSync(process.argv[1])) await main();
