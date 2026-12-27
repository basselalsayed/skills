// Merge commits are exempt; the merged commits are still checked.
export const cases = [
  {
    name: "merge commit without entry passes",
    expect: "pass",
    build(repo) {
      const base = repo.activate();
      repo.git("checkout", "-q", "-b", "topic");
      repo.change("feat: on topic", { file: "topic.txt", log: "docs/changelog/2026-10-24-topic.md" });
      repo.git("checkout", "-q", "main");
      repo.change("feat: on main", { file: "main.txt" });
      repo.git("-c", "user.name=Dev", "-c", "user.email=dev@example.com", "merge", "-q", "--no-ff", "--no-edit", "topic");
      return `${base}..HEAD`;
    },
  },
  {
    name: "merged commit without entry still fails",
    expect: "fail",
    match: /feat: unlogged on topic: does not add/,
    build(repo) {
      const base = repo.activate();
      repo.git("checkout", "-q", "-b", "topic");
      repo.change("feat: unlogged on topic", { file: "topic.txt", entry: false });
      repo.git("checkout", "-q", "main");
      repo.git("-c", "user.name=Dev", "-c", "user.email=dev@example.com", "merge", "-q", "--no-ff", "--no-edit", "topic");
      return `${base}..HEAD`;
    },
  },
];
