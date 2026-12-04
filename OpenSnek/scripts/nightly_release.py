"""Plan a nightly against the last published nightly and the checked-out main commit."""
from datetime import datetime, timezone
import os
import re
import subprocess


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def last_published_nightly():
    # A failed upload may leave a draft. Only a public release advances the baseline.
    records = subprocess.check_output([
        "gh", "api", "--paginate", "repos/{owner}/{repo}/releases?per_page=100",
        "--jq", '.[] | select((.draft | not) and .prerelease and (.tag_name | startswith("nightly-"))) | [.published_at, .tag_name] | @tsv',
    ], text=True).splitlines()
    return max(records).split("\t", 1) if records else (None, None)


def ahead_of_nightly(last_tag):
    if last_tag is None:
        return True
    baseline = git("rev-parse", "--verify", f"refs/tags/{last_tag}^{{commit}}")
    if baseline == git("rev-parse", "HEAD"):
        return False
    result = subprocess.run(["git", "merge-base", "--is-ancestor", baseline, "HEAD"])
    if result.returncode == 1:
        return False
    result.check_returncode()
    return True


def nightly_version_prefix(tags):
    # Sort stable above RC for the same core version. After an RC, extend its
    # prerelease identifiers so the next RC and the final release still outrank us.
    versions = []
    for tag in tags:
        match = re.fullmatch(r"v(\d+)\.(\d+)\.(\d+)(?:-rc\.(\d+))?", tag)
        if match:
            major, minor, patch, rc = match.groups()
            versions.append((int(major), int(minor), int(patch), rc is None, int(rc or 0)))
    major, minor, patch, stable, rc = max(versions, default=(0, 0, 0, True, 0))
    if stable:
        return f"{major}.{minor}.{patch + 1}-nightly"
    return f"{major}.{minor}.{patch}-rc.{rc}.nightly"


if __name__ == "__main__":
    published_at, previous = last_published_nightly()
    today = datetime.now(timezone.utc).date().isoformat()
    if os.environ.get("GITHUB_EVENT_NAME") == "schedule" and published_at and published_at[:10] == today:
        print(f"Skipping scheduled nightly: {previous} already published on {today} UTC.")
    elif ahead_of_nightly(previous):
        tags = git("tag", "--merged", "HEAD", "--list", "v*").splitlines()
        with open(os.environ["GITHUB_OUTPUT"], "a") as output:
            print(f"sha={git('rev-parse', 'HEAD')}", file=output)
            print(f"version_prefix={nightly_version_prefix(tags)}", file=output)
            print(f"previous={previous or ''}", file=output)
    else:
        print(f"Skipping nightly: main has not advanced from {previous}.")
