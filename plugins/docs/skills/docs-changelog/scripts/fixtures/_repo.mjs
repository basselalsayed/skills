// Builds throwaway git repos for check-changelog.mjs --self-test.
// Each fixture file exports `cases`: { name, expect, match?, build(repo) => "<base>..<head>" }.

import { execFileSync } from "node:child_process";
import { appendFileSync, existsSync, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";

export const DATE = "2026-10-23T12:00:00+02:00";
export const LOG = "docs/changelog/2026-10-23-work.md";
export const logFile = (...subjects) => `# Work\n\nWhy this branch exists.\n\n## Commits\n${subjects.map((s) => `- ${s}\n`).join("")}`;

const DEV = { name: "Dev", email: "dev@example.com" };

export function makeRepo(dir) {
  const baseEnv = {
    ...process.env,
    GIT_CONFIG_GLOBAL: "/dev/null",
    GIT_CONFIG_NOSYSTEM: "1",
  };
  const run = (args, env = {}) =>
    execFileSync("git", ["-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", ...args], {
      cwd: dir,
      encoding: "utf8",
      stdio: ["ignore", "pipe", "pipe"],
      env: { ...baseEnv, ...env },
    }).trim();

  run(["init", "-q", "-b", "main"]);

  const repo = {
    dir,
    git: (...args) => run(args),
    head: () => run(["rev-parse", "HEAD"]),
    write(path, content) {
      mkdirSync(dirname(join(dir, path)), { recursive: true });
      writeFileSync(join(dir, path), content);
    },
    append(path, content) {
      mkdirSync(dirname(join(dir, path)), { recursive: true });
      appendFileSync(join(dir, path), content);
    },
    rm(path) {
      rmSync(join(dir, path));
    },
    // List `subject` in the branch file `log`, creating it if needed.
    entry(subject, log = LOG) {
      if (!existsSync(join(dir, log))) repo.write(log, logFile());
      repo.append(log, `- ${subject}\n`);
    },
    // Stage everything and commit. Returns the new SHA.
    commit(message, { date = DATE, author = DEV, committer = author, amend = false } = {}) {
      run(["add", "-A"]);
      run(["commit", "-q", "--allow-empty", ...(amend ? ["--amend"] : []), `--date=${date}`, "-m", message], {
        GIT_AUTHOR_NAME: author.name,
        GIT_AUTHOR_EMAIL: author.email,
        GIT_AUTHOR_DATE: date,
        GIT_COMMITTER_NAME: committer.name,
        GIT_COMMITTER_EMAIL: committer.email,
        GIT_COMMITTER_DATE: date,
      });
      return repo.head();
    },
    // A code change plus its entry, committed.
    change(subject, { log = LOG, date = DATE, file = "src.txt", entry = true, ...opts } = {}) {
      repo.append(file, `${subject}\n`);
      if (entry) repo.entry(subject, log);
      return repo.commit(subject, { date, ...opts });
    },
    // Pre-boundary history, then the activation commit adding docs/changelog/README.md.
    // Returns the SHA of the last pre-boundary commit (a valid range base).
    activate({ sha = false } = {}) {
      repo.append("README.md", "# project\n");
      repo.commit("chore: initial commit");
      const before = repo.head();
      repo.write("docs/changelog/README.md", "# Changelog\n\nActivation boundary: PENDING\n");
      repo.entry("docs: add changelog");
      const boundary = repo.commit("docs: add changelog");
      if (sha) {
        repo.write("docs/changelog/README.md", `# Changelog\n\nActivation boundary: ${boundary}\n`);
        repo.entry("docs: record activation boundary");
        repo.commit("docs: record activation boundary");
      }
      return before;
    },
  };
  return repo;
}
