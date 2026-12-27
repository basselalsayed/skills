// The file listing a revert must say what it reverts (SHA prefix or subject).
import { LOG, logFile } from "./_repo.mjs";

const revert = (repo, subject, sha, why) => {
  repo.append("src.txt", "undo\n");
  repo.write(LOG, logFile("docs: add changelog", "feat: risky", subject).replace("Why this branch exists.", why));
  repo.commit(`${subject}\n\nThis reverts commit ${sha}.`);
};

export const cases = [
  {
    name: 'git-style Revert "..." of a listed commit passes',
    expect: "pass",
    build(repo) {
      const base = repo.activate();
      revert(repo, 'Revert "feat: risky"', repo.change("feat: risky"), "It broke the build.");
      return `${base}..HEAD`;
    },
  },
  {
    name: "revert naming the SHA passes",
    expect: "pass",
    build(repo) {
      const base = repo.activate();
      const sha = repo.change("feat: risky");
      revert(repo, "revert: back out the widget", sha, `Undoes ${sha.slice(0, 7)}; it broke the build.`);
      return `${base}..HEAD`;
    },
  },
  {
    name: "revert that does not say what it undoes fails",
    expect: "fail",
    match: /does not say what this revert undoes/,
    build(repo) {
      const base = repo.activate();
      revert(repo, "revert: back out the widget", repo.change("feat: risky"), "Undo.");
      return `${base}..HEAD`;
    },
  },
];
