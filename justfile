# List the recipes
default:
    @just --list

# Generate repositories from the working tree for several sets of parts and
# check them, then check that `copier update` brings in a template change
test:
    #!/usr/bin/env bash
    set -euo pipefail
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    # The working tree is the template under test: its uncommitted changes are expected
    export PYTHONWARNINGS=ignore
    export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
    export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
    # The template's own pull request, on CI, is none of the generated repos' (GIT-1, GIT-2)
    unset GITHUB_EVENT_NAME GITHUB_EVENT_PATH
    all=(api web www cli proto infra docs rules)

    # Generates <project>/main with the parts given as JSON, then checks that
    # it holds exactly those part folders, plus rules, and that its recipes run
    check_parts() {
        local project="$1" parts="$2" dst="$tmp/$1/main" part
        copier copy --quiet --vcs-ref HEAD --defaults --data taisk_workspace=example --data taisk_space=TST --data "parts=$parts" . "$dst"
        for part in "${all[@]}"; do
            if [ "$part" = rules ] || grep -q "\"$part\"" <<< "$parts"; then
                test -f "$dst/$part/justfile" || { echo "$project: $part/ missing"; exit 1; }
            else
                test ! -e "$dst/$part" || { echo "$project: $part/ not chosen, yet generated"; exit 1; }
            fi
        done
        grep -qx "# $project" "$dst/README.md" || { echo "$project: not named after its folder"; exit 1; }
        # A valid workflow, with a lint, test and build check for each part, rules included
        actionlint -shellcheck= "$dst/.github/workflows/ci.yml" || { echo "$project: CI workflow invalid"; exit 1; }
        for part in "${all[@]}"; do
            for verb in lint test build; do
                if [ "$part" = rules ] || grep -q "\"$part\"" <<< "$parts"; then
                    grep -qx "    name: .* $verb $part" "$dst/.github/workflows/ci.yml" || { echo "$project: no $verb $part CI job"; exit 1; }
                else
                    ! grep -qx "    name: .* $verb $part" "$dst/.github/workflows/ci.yml" || { echo "$project: $verb $part CI job, yet $part not chosen"; exit 1; }
                fi
            done
        done
        # As on a new machine: the pinned tools installed by setup, then the
        # checks, with the tools in PATH as direnv and CI put them
        mise trust --quiet "$dst"
        (cd "$dst" && {{ just_executable() }} setup > /dev/null && mise exec -- just check > /dev/null && mise exec -- just build > /dev/null) \
            || { echo "$project: just setup, check or build fails"; exit 1; }
        echo "✓ $project: $parts"
    }
    check_parts none '[]'
    check_parts cli-only '["cli"]'
    check_parts everything '["api","web","www","cli","proto","infra","docs"]'

    # A repo pins only the tools of the parts it has
    ! grep -qE '^(go|golangci-lint|gotestsum|bun|biome|buf|opentofu|rumdl) =' "$tmp/none/main/mise.toml" \
        || { echo "none: pins a part's tool"; exit 1; }
    for tool in go golangci-lint gotestsum; do
        grep -q "^$tool = " "$tmp/cli-only/main/mise.toml" || { echo "cli-only: $tool not pinned"; exit 1; }
    done
    ! grep -qE '^(bun|biome|buf|opentofu|rumdl) =' "$tmp/cli-only/main/mise.toml" \
        || { echo "cli-only: pins another part's tool"; exit 1; }
    echo "✓ a repo pins only its parts' tools"

    # doctor names what the machine lacks, and fails
    out=$(cd "$tmp/none/main" && SOPS_AGE_KEY_FILE=/nonexistent {{ just_executable() }} doctor 2>&1) \
        && { echo "doctor: passes without an age key"; exit 1; }
    grep -q '^✗ age key in /nonexistent: ' <<< "$out" || { echo "doctor: missing age key not named"; echo "$out"; exit 1; }
    grep -q '^✓ mise tools installed' <<< "$out" || { echo "doctor: tools reported missing after setup"; echo "$out"; exit 1; }
    echo "✓ doctor names a missing age key and fails"

    # The git hooks, in a repository whose rules/ part gets stub recipes:
    # fmt formats probe.txt, lint and test fail on a marker in it, setup leaves a trace
    dst="$tmp/hooks/main"
    copier copy --quiet --vcs-ref HEAD --defaults --data taisk_workspace=example --data taisk_space=TST . "$dst"
    cat > "$dst/rules/justfile" <<'EOF'
    setup:
        @touch "$(git rev-parse --git-dir)/setup-ran"
    fmt:
        if [ -f ../probe.txt ]; then sed 's/UNFORMATTED/formatted/' ../probe.txt > ../probe.tmp && mv ../probe.tmp ../probe.txt; fi
    lint:
        ! grep -q LINT_ERROR ../probe.txt 2> /dev/null
    test:
        ! grep -q TEST_FAIL ../probe.txt 2> /dev/null
    build:
    EOF
    (
        # A worktree is a new folder: trust the one holding them all
        export MISE_TRUSTED_CONFIG_PATHS="$tmp/hooks"
        cd "$dst"
        git init --quiet --initial-branch main
        git add --all
        git commit --quiet --no-verify --message "Generate from template"
        {{ just_executable() }} setup > /dev/null
        mise exec -- lefthook check-install > /dev/null || { echo "hooks: not installed by just setup"; exit 1; }
        # Whether setup ran since last asked
        ran() { test -f "$(git rev-parse --git-dir)/setup-ran" && rm "$(git rev-parse --git-dir)/setup-ran"; }
        ran

        echo UNFORMATTED > probe.txt
        git add probe.txt
        git commit --quiet --message "Add a probe" > /dev/null 2>&1 || { echo "pre-commit: fails on a clean commit"; exit 1; }
        test "$(git show HEAD:probe.txt)" = formatted || { echo "pre-commit: file not committed formatted"; exit 1; }
        echo "✓ pre-commit commits a file formatted"

        echo LINT_ERROR > probe.txt
        git add probe.txt
        git commit --quiet --message "Break lint" > /dev/null 2>&1 && { echo "pre-commit: lint error committed"; exit 1; }
        echo "✓ pre-commit refuses a lint error"

        git checkout --quiet -b side > /dev/null 2>&1
        ran || { echo "post-checkout: setup not run on a branch checkout"; exit 1; }
        git checkout --quiet HEAD -- probe.txt > /dev/null 2>&1
        git commit --quiet --allow-empty --no-verify --message "Side"
        git checkout --quiet main > /dev/null 2>&1
        git merge --quiet --no-ff --no-commit side > /dev/null 2>&1
        echo LINT_ERROR > probe.txt
        git add probe.txt
        git commit --quiet --no-edit > /dev/null 2>&1 || { echo "pre-commit: runs during a merge"; exit 1; }
        echo "✓ pre-commit skipped during a merge"

        git init --quiet --bare ../origin.git
        git remote add origin ../origin.git
        echo TEST_FAIL > probe.txt
        git commit --quiet --no-verify --all --message "Break tests"
        git push --quiet origin main > /dev/null 2>&1 && { echo "pre-push: failing test pushed"; exit 1; }
        echo formatted > probe.txt
        git commit --quiet --no-verify --all --message "Fix tests"
        git push --quiet origin main > /dev/null 2>&1 || { echo "pre-push: passing check refused"; exit 1; }
        echo "✓ pre-push refuses a failing test"

        # Cleared after the checkout above
        ran || true
        git worktree add --quiet ../feature -b feature > /dev/null 2>&1
        (cd ../feature && ran) || { echo "post-checkout: setup not run by git worktree add"; exit 1; }
        echo "✓ git worktree add runs setup"

        (cd ../feature && git commit --quiet --allow-empty --no-verify --message "Feature" && git push --quiet --no-verify origin feature)
        git pull --quiet --no-rebase origin feature > /dev/null 2>&1
        ran || { echo "post-merge: setup not run by git pull"; exit 1; }
        git commit --quiet --allow-empty --no-verify --message "Main"
        git checkout --quiet -b topic HEAD~1 > /dev/null 2>&1 && ran
        git commit --quiet --allow-empty --no-verify --message "Topic"
        git rebase --quiet main > /dev/null 2>&1
        ran || { echo "post-rewrite: setup not run by git rebase"; exit 1; }
        echo "✓ git pull and git rebase run setup"

        # The installed hook aborts when lefthook is nowhere to be found: not
        # in PATH, nor where it was installed from (an absolute path)
        sed -E 's#^([[:space:]]*elif) /[^ ]+ -h#\1 false#' .git/hooks/pre-commit > ../pre-commit
        out=$(env -i HOME="$tmp" PATH=/usr/bin:/bin sh ../pre-commit 2>&1) \
            && { echo "hooks: skipped when lefthook is missing"; exit 1; }
        grep -q "Can't find lefthook" <<< "$out" || { echo "hooks: lefthook missing, yet not said"; echo "$out"; exit 1; }
        echo "✓ hooks fail when lefthook is missing"
    )

    # The CI runs where it was asked to: GitHub's runner by default, or a self-hosted one
    grep -qx '    runs-on: ubuntu-latest' "$tmp/none/main/.github/workflows/ci.yml" \
        || { echo "CI runner: not ubuntu-latest by default"; exit 1; }
    copier copy --quiet --vcs-ref HEAD --defaults --data taisk_workspace=example --data taisk_space=TST --data ci_runner=self-hosted . "$tmp/self-hosted/main"
    grep -qx '    runs-on: self-hosted' "$tmp/self-hosted/main/.github/workflows/ci.yml" \
        || { echo "CI runner: self-hosted not applied"; exit 1; }
    echo "✓ CI runner: ubuntu-latest by default, self-hosted when asked"

    # Each tracker asks for its own settings, and the README links to it
    grep -q '](https://example.taisk.app)' "$tmp/none/main/README.md" \
        || { echo "tracker: Taisk not the default"; exit 1; }
    copier copy --quiet --vcs-ref HEAD --defaults --data tracker=linear --data linear_workspace=example --data linear_team=IA . "$tmp/linear/main"
    grep -q '](https://linear.app/example/team/IA)' "$tmp/linear/main/README.md" \
        || { echo "tracker: Linear team not linked"; exit 1; }
    grep -q 'github_issues := "false"' "$tmp/linear/main/justfile" \
        || { echo "tracker: GitHub Issues left on with Linear"; exit 1; }
    copier copy --quiet --vcs-ref HEAD --defaults --data tracker=github . "$tmp/github/main"
    grep -q '](https://github.com/christophe-dufour/github/issues)' "$tmp/github/main/README.md" \
        || { echo "tracker: GitHub Issues not linked"; exit 1; }
    grep -q 'github_issues := "true"' "$tmp/github/main/justfile" \
        || { echo "tracker: GitHub Issues off while they are the tracker"; exit 1; }
    echo "✓ tracker: Taisk by default, Linear and GitHub Issues when asked"

    # Each tracker's rules hold against their fixtures (Taisk's ran with just check)
    for tracker in linear github; do
        mise trust --quiet "$tmp/$tracker/main"
        (cd "$tmp/$tracker/main" && {{ just_executable() }} rules::test > /dev/null) \
            || { echo "rules: $tracker's checks fail their fixtures"; exit 1; }
    done
    echo "✓ rules: each tracker's checks pass their fixtures"

    # The rules runner fails on a check its fixtures don't prove, and on a rule
    # with neither a check nor a reason
    dst="$tmp/none/main"
    # expect_rules_failure <what> <line the runner must print>
    expect_rules_failure() {
        local out
        out=$(cd "$dst" && {{ just_executable() }} rules::test 2>&1) && { echo "rules: passes $1"; exit 1; }
        grep -qF -- "$2" <<< "$out" || { echo "rules: $1, yet not said"; echo "$out"; exit 1; }
    }
    cp "$dst/rules/GIT-1/good-task-branch.json" "$dst/rules/GIT-1/bad-in-name-only.json"
    expect_rules_failure "a check accepting a bad fixture" "✗ GIT-1: accepts bad-in-name-only.json"
    rm "$dst/rules/GIT-1/bad-in-name-only.json"
    cp "$dst/rules/GIT-1/bad-no-number.json" "$dst/rules/GIT-1/good-in-name-only.json"
    expect_rules_failure "a check rejecting a good fixture" "✗ GIT-1: rejects good-in-name-only.json"
    rm "$dst/rules/GIT-1/good-in-name-only.json"
    echo '- **GIT-9** A rule with no folder.' >> "$dst/.claude/rules/git.md"
    expect_rules_failure "a rule with no folder" "✗ GIT-9: no rules/GIT-9/ folder"
    mkdir "$dst/rules/GIT-9"
    expect_rules_failure "a rule with neither a check nor a reason" "✗ GIT-9: rules/GIT-9/ has neither"
    echo "Nothing to check it against." > "$dst/rules/GIT-9/unchecked.md"
    (cd "$dst" && {{ just_executable() }} rules::test > /dev/null) || { echo "rules: an unchecked rule with a reason fails"; exit 1; }
    echo "✓ rules: a check its fixtures don't prove, or a rule with neither check nor reason, fails"

    # A copy of the working tree as a template repository of its own, so that
    # a commit to it can be brought into a repository generated before
    src="$tmp/template"
    mkdir "$src"
    # Files deleted from the working tree are left out; symlinks are kept
    while IFS= read -r -d '' file; do
        if [ -e "$file" ] || [ -L "$file" ]; then rsync --links --relative "$file" "$src/"; fi
    done < <(git ls-files --cached --others --exclude-standard -z)
    git -C "$src" init --quiet --initial-branch main
    git -C "$src" add --all
    git -C "$src" commit --quiet --message "Template"

    dst="$tmp/updated/main"
    copier copy --quiet --defaults --data taisk_workspace=example --data taisk_space=TST "$src" "$dst"
    git -C "$dst" init --quiet --initial-branch main
    git -C "$dst" add --all
    git -C "$dst" commit --quiet --message "Generate from template"

    echo probe > "$src/template/UPDATE_PROBE"
    git -C "$src" add --all
    git -C "$src" commit --quiet --message "Add a probe"
    (cd "$dst" && copier update --quiet --defaults)
    test -f "$dst/UPDATE_PROBE" || { echo "copier update: template change not brought in"; exit 1; }
    echo "✓ copier update brings in a template change"
