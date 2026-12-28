// fixup!/squash! commits need no line of their own once their target is listed.
const fix = (repo, message) => {
  repo.append("src.txt", "fix\n");
  repo.commit(message);
};

export const cases = [
  {
    name: "fixup! of a listed commit passes",
    expect: "pass",
    build(repo) {
      const base = repo.activate();
      repo.change("feat: widget");
      fix(repo, "fixup! feat: widget");
      return `${base}..HEAD`;
    },
  },
  {
    name: "range of only fixup! commits passes when the target is listed before it",
    expect: "pass",
    build(repo) {
      repo.activate();
      const base = repo.change("feat: widget");
      fix(repo, "fixup! feat: widget");
      return `${base}..HEAD`;
    },
  },
  {
    name: "fixup! passes with git config that decorates output",
    expect: "pass",
    build(repo) {
      const base = repo.activate();
      repo.git("config", "grep.lineNumber", "true");
      repo.git("config", "color.ui", "always");
      repo.change("feat: widget");
      fix(repo, "fixup! feat: widget");
      return `${base}..HEAD`;
    },
  },
  {
    name: "squash! fixup! chain of a listed commit passes",
    expect: "pass",
    build(repo) {
      const base = repo.activate();
      repo.change("feat: gadget");
      fix(repo, "squash! fixup! feat: gadget");
      return `${base}..HEAD`;
    },
  },
  {
    name: "fixup! of an unlisted commit fails",
    expect: "fail",
    match: /fixup! feat: widget: does not add "- feat: widget"/,
    build(repo) {
      const base = repo.activate();
      fix(repo, "fixup! feat: widget");
      return `${base}..HEAD`;
    },
  },
  {
    name: "fixup! whose target only contains a listed subject fails",
    expect: "fail",
    match: /fixup! feat: wid: does not add/,
    build(repo) {
      const base = repo.activate();
      repo.change("feat: widget");
      fix(repo, "fixup! feat: wid");
      return `${base}..HEAD`;
    },
  },
];
