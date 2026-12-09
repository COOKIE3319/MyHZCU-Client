#!/usr/bin/env bash
set -euo pipefail

tag="${RELEASE_TAG:?Set RELEASE_TAG}"
component='(0|[1-9][0-9]*)'
if [[ ! "$tag" =~ ^v($component\.$component\.$component)(-rc\.[1-9][0-9]*)?$ ]]; then
  echo "::error::Use vX.Y.Z or vX.Y.Z-rc.N (N starts at 1)."
  exit 1
fi
version="${BASH_REMATCH[1]}"
app_version="$(sed -nE 's/^version:[[:space:]]*([0-9]+\.[0-9]+\.[0-9]+)\+[1-9][0-9]*[[:space:]]*$/\1/p' pubspec.yaml)"
if [[ "$version" != "$app_version" ]]; then
  echo "::error::Tag version must match version: X.Y.Z+N in pubspec.yaml."
  exit 1
fi

if ! git merge-base --is-ancestor HEAD refs/remotes/origin/main; then
  echo "::error::Release source must be a commit already merged into main."
  exit 1
fi

if [[ "$tag" == *-rc.* ]]; then
  printf 'distribution=false\n' >> "$GITHUB_OUTPUT"
  exit
fi

if [[ "${GITHUB_EVENT_NAME:-}" == workflow_dispatch ]]; then
  echo "::error::A manual dry run must use a candidate tag."
  exit 1
fi

commit="$(git rev-parse HEAD)"
while IFS= read -r candidate; do
  [[ "$candidate" =~ ^v[0-9]+\.[0-9]+\.[0-9]+-rc\.[1-9][0-9]*$ ]] || continue
  [[ "$(git rev-parse "refs/tags/$candidate^{commit}")" == "$commit" ]] || continue
  status="$(gh release view "$candidate" --repo "$GITHUB_REPOSITORY" \
    --json isDraft,isPrerelease --jq '(.isPrerelease and (.isDraft | not))' 2>/dev/null)" || continue
  if [[ "$status" == true ]]; then
    printf 'distribution=true\n' >> "$GITHUB_OUTPUT"
    exit
  fi
done < <(git tag --list "v$version-rc.*")

echo "::error::Publish a matching candidate from this exact commit before tagging the stable release."
exit 1
