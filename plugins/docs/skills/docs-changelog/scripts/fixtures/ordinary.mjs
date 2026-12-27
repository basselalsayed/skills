// Ordinary development commits: listed, missing, misplaced, or in a malformed file.
import { LOG, logFile } from "./_repo.mjs";

const OTHER = "docs/changelog/2026-10-24-other.md";

export const cases = [
  {
    name: "listed commits pass, in one file or several",
    expect: "pass",
    build(repo) {
      const base = repo.activate();
      repo.change("feat(api): add health route");
      repo.change("fix(api): handle timeout", { log: OTHER });
      return `${base}..HEAD`;
    },
  },
  {
    name: "commit touching only README.md fails",
    expect: "fail",
    match: /docs: tweak readme: does not add "- docs: tweak readme"/,
    build(repo) {
      const base = repo.activate();
      repo.append("README.md", "more\n");
      repo.commit("docs: tweak readme");
      return `${base}..HEAD`;
    },
  },
  {
    name: "line in an old day-file does not count",
    expect: "fail",
    match: /feat: old habit: does not add/,
    build(repo) {
      const base = repo.activate();
      repo.append("src.txt", "x\n");
      repo.append("docs/changelog/23-10-2026.md", "# 23-10-2026\n## feat: old habit\n- feat: old habit\n");
      repo.commit("feat: old habit");
      return `${base}..HEAD`;
    },
  },
  {
    name: "file without a summary fails",
    expect: "fail",
    match: /2026-10-24-other\.md has no summary/,
    build(repo) {
      const base = repo.activate();
      repo.append("src.txt", "x\n");
      repo.write(OTHER, "# Other\n- PR: #4 · Refs: F-001\n\n## Commits\n- feat: bare\n");
      repo.commit("feat: bare");
      return `${base}..HEAD`;
    },
  },
  {
    name: "summary written as bullets passes",
    expect: "pass",
    build(repo) {
      const base = repo.activate();
      repo.append("src.txt", "x\n");
      repo.write(OTHER, "# Other\n\n- Faster\n- Smaller\n\n## Commits\n- feat: bullets\n");
      repo.commit("feat: bullets");
      return `${base}..HEAD`;
    },
  },
  {
    name: "subject outside the Commits list fails",
    expect: "fail",
    match: /is not under "## Commits"/,
    build(repo) {
      const base = repo.activate();
      repo.append("src.txt", "x\n");
      repo.write(OTHER, "# Other\n\nWhy.\n\n- feat: misplaced\n\n## Commits\n");
      repo.commit("feat: misplaced");
      return `${base}..HEAD`;
    },
  },
  {
    name: "listed subject that differs from the commit fails",
    expect: "fail",
    match: /does not add "- feat: real subject"/,
    build(repo) {
      const base = repo.activate();
      repo.append("src.txt", "x\n");
      repo.entry("feat: other subject");
      repo.commit("feat: real subject");
      return `${base}..HEAD`;
    },
  },
  {
    name: "line added by an earlier commit does not count",
    expect: "fail",
    match: /feat: second: does not add/,
    build(repo) {
      const base = repo.activate();
      repo.append("src.txt", "x\n");
      repo.entry("feat: second");
      repo.entry("feat: first");
      repo.commit("feat: first");
      repo.append("src.txt", "y\n");
      repo.commit("feat: second");
      return `${base}..HEAD`;
    },
  },
  {
    name: "line removed later in the range fails",
    expect: "fail",
    match: /feat: erased: "- feat: erased" is not under/,
    build(repo) {
      const base = repo.activate();
      repo.change("feat: erased");
      repo.write(LOG, logFile("docs: add changelog", "feat: next"));
      repo.commit("feat: next");
      return `${base}..HEAD`;
    },
  },
  {
    name: "renamed branch file passes",
    expect: "pass",
    build(repo) {
      const base = repo.activate();
      repo.change("feat: before rename");
      repo.git("mv", LOG, OTHER);
      repo.change("docs: rename the entry", { log: OTHER });
      return `${base}..HEAD`;
    },
  },
  {
    name: "very long commit message passes",
    expect: "pass",
    build(repo) {
      const base = repo.activate();
      repo.change("feat: verbose");
      repo.write("message.txt", `feat: verbose\n\n${"long line\n".repeat(130000)}`);
      repo.git("-c", "user.name=Dev", "-c", "user.email=dev@example.com", "commit", "-q", "--amend", "-F", "message.txt");
      return `${base}..HEAD`;
    },
  },
  {
    name: "empty range passes",
    expect: "pass",
    build(repo) {
      repo.activate();
      return "HEAD..HEAD";
    },
  },
  {
    name: "all-zero base (new branch push) passes",
    expect: "pass",
    build(repo) {
      repo.activate();
      repo.append("src.txt", "no entry\n");
      repo.commit("feat: no entry");
      return `${"0".repeat(40)}..HEAD`;
    },
  },
];
