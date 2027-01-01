#!/bin/bash
# Check the stable upstream release without fetching tags or changing the checkout.
# Exit 0 when included, 10 for review, or 1 when the check could not run.
set -euo pipefail
cd "$(dirname "$0")/.."

repo=abue-ammar/tinycast
if ! tag=$(gh api --hostname github.com "repos/$repo/releases/latest" --jq '.tag_name'); then
    echo "Could not read the upstream release from GitHub." >&2
    exit 1
fi
if [[ ! $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "GitHub returned an unexpected stable release tag." >&2
    exit 1
fi
if ! git rev-parse --verify --quiet HEAD >/dev/null; then
    echo "Cannot identify the current checkout." >&2
    exit 1
fi

echo "https://github.com/$repo/releases/tag/$tag"
if git rev-parse --verify --quiet "refs/tags/$tag^{commit}" >/dev/null; then
    if git merge-base --is-ancestor "refs/tags/$tag" HEAD; then
        echo "This checkout includes $tag."
        exit 0
    elif [[ $? -ne 1 ]]; then
        echo "Could not check the release ancestry." >&2
        exit 1
    fi
    echo "Review $tag. It is not an ancestor of this checkout."
else
    echo "Review $tag. The tag is missing locally, so its ancestry is unknown."
fi
exit 10
