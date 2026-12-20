---
name: add-rule
description: Add a rule to this repository, with the check that enforces it and the fixtures that prove the check. Use when asked to add, write or enforce a rule or convention.
---

# Add a rule

A rule is one line in `.claude/rules/<area>.md`, and a folder `rules/<ID>/` that proves it is enforced (see `rules/run`).

1. **Write the rule.** Pick the area file (`git.md`, `ci.md`, `tooling.md`…, or a new one) and add one line: `- **<AREA>-<n>** <the rule, in one sentence, imperative>`, with the next free number of that area.
2. **Choose how it is enforced**, the first that can see it:
   1. a rule of a linter the part already runs (its `lint` recipe): enable it in the linter's config;
   2. an [ast-grep](https://ast-grep.github.io) rule, for a code pattern no linter has;
   3. a custom check, for rules about the repository itself (files, CI, git): a script;
   4. none: write `rules/<ID>/unchecked.md`, whose first line says why it can't be checked, then stop.
3. **Write `rules/<ID>/check`**, executable, in Bash; it may call `jq`, `yq` and the tools in `mise.toml`.
   - Given a path, it checks that fixture; given none, it checks the repository, from its root.
   - It exits 0 when the rule holds; otherwise it prints what breaks the rule and how to fix it, and exits 1.
   - For a linter or ast-grep rule, it runs the linter on the path given, or on the repository.
4. **Write the fixtures** in `rules/<ID>/`: files or folders named `bad-<what is wrong>` (at least one, one per way to break the rule) and `good-<case>` (the cases a careless check would reject).
5. **Prove it**: `just rules::test` must show `✓ <ID>`, then `just rules::lint` must pass on the repository; fix the code it reports, or the rule.
