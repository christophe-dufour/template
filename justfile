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
        # As on a new machine: the pinned tools installed by setup, then the checks
        mise trust --quiet "$dst"
        (cd "$dst" && {{ just_executable() }} setup > /dev/null && {{ just_executable() }} check > /dev/null) \
            || { echo "$project: just setup or just check fails"; exit 1; }
        echo "✓ $project: $parts"
    }
    check_parts none '[]'
    check_parts cli-only '["cli"]'
    check_parts everything '["api","web","www","cli","proto","infra","docs"]'

    # doctor names what the machine lacks, and fails
    out=$(cd "$tmp/none/main" && SOPS_AGE_KEY_FILE=/nonexistent {{ just_executable() }} doctor 2>&1) \
        && { echo "doctor: passes without an age key"; exit 1; }
    grep -q '^✗ age key in /nonexistent: ' <<< "$out" || { echo "doctor: missing age key not named"; echo "$out"; exit 1; }
    grep -q '^✓ mise tools installed' <<< "$out" || { echo "doctor: tools reported missing after setup"; echo "$out"; exit 1; }
    echo "✓ doctor names a missing age key and fails"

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

    # A copy of the working tree as a template repository of its own, so that
    # a commit to it can be brought into a repository generated before
    src="$tmp/template"
    mkdir "$src"
    git ls-files --cached --others --exclude-standard -z | xargs -0 -I {} rsync --relative {} "$src/"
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
