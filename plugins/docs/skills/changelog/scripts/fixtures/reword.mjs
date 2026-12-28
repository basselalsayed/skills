// After a reword/amend the commit is checked as amended.
import { LOG, logFile } from "./_repo.mjs";

export const cases = [
  {
    name: "reworded subject with an updated line passes",
    expect: "pass",
    build(repo) {
      const base = repo.activate();
      repo.change("feat: old name");
      repo.write(LOG, logFile("docs: add changelog", "feat: new name"));
      repo.commit("feat: new name", { amend: true });
      return `${base}..HEAD`;
    },
  },
  {
    name: "reworded subject with a stale line fails",
    expect: "fail",
    match: /does not add "- feat: new name"/,
    build(repo) {
      const base = repo.activate();
      repo.change("feat: old name");
      repo.commit("feat: new name", { amend: true });
      return `${base}..HEAD`;
    },
  },
  {
    name: "redated commit passes without changes",
    expect: "pass",
    build(repo) {
      const base = repo.activate();
      repo.change("feat: moved");
      repo.commit("feat: moved", { amend: true, date: "2026-11-02T09:00:00+02:00" });
      return `${base}..HEAD`;
    },
  },
];
