#!/bin/bash
# Prepare a new version through a pull request, then tag it after merging.
# Usage:
#   scripts/release.sh 1.13.0 ["Short description"]
#   scripts/release.sh --tag 1.13.0 ["Short description"]
set -euo pipefail
cd "$(dirname "$0")/.."

MODE=prepare
if [ "${1:-}" = "--tag" ]; then
  MODE=tag
  shift
fi
VERSION="${1:?Missing version, e.g. 1.13.0}"
NOTE="${2:-HasiShot $VERSION}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Format: MAJOR.MINOR.PATCH"; exit 1; }
[ "$(git branch --show-current)" = "main" ] || { echo "Run this script on main"; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Working tree is not clean; commit or stash changes first"; exit 1; }

for ident in GIT_AUTHOR_IDENT GIT_COMMITTER_IDENT; do
  value="$(git var "$ident")"
  case "$value" in
    *"<"*@users.noreply.github.com">"*) ;;
    *)
      echo "Set git user.email to your GitHub noreply address before releasing (check author and committer)." >&2
      exit 1
      ;;
  esac
done

git fetch origin main --tags
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || {
  echo "Local main does not match origin/main; update main first" >&2
  exit 1
}
if git show-ref --verify --quiet "refs/tags/v$VERSION"; then
  echo "Tag v$VERSION already exists" >&2
  exit 1
fi

REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"

if [ "$MODE" = "tag" ]; then
  CURRENT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
  [ "$CURRENT" = "$VERSION" ] || { echo "main is at version $CURRENT, expected $VERSION. Merge the release PR first." >&2; exit 1; }
  git tag -a "v$VERSION" -m "$NOTE"
  git push origin "v$VERSION"
  echo "Tag v$VERSION pushed. Builds: https://github.com/$REPO/actions"
  echo "Release assets: https://github.com/$REPO/releases/tag/v$VERSION"
  exit 0
fi

BRANCH="release/v$VERSION"
if git show-ref --verify --quiet "refs/heads/$BRANCH"; then
  echo "Branch $BRANCH already exists" >&2
  exit 1
fi

OLD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Resources/Info.plist)"
git switch -c "$BRANCH"
sed -i '' "s|<key>CFBundleShortVersionString</key><string>$OLD</string>|<key>CFBundleShortVersionString</key><string>$VERSION</string>|; s|<key>CFBundleVersion</key><string>$BUILD</string>|<key>CFBundleVersion</key><string>$((BUILD + 1))</string>|" Resources/Info.plist
sed -i '' "s|<Version>[0-9.]*</Version>|<Version>$VERSION</Version>|" windows/HasiShot.App/HasiShot.App.csproj
sed -i '' "s|#define MyAppVersion \"[0-9.]*\"|#define MyAppVersion \"$VERSION\"|g" windows/installer/HasiShot.iss
sed -i '' "s|<assemblyIdentity version=\"[0-9.]*\"|<assemblyIdentity version=\"$VERSION.0\"|g" windows/HasiShot.App/app.manifest

swift test --scratch-path "$HOME/Library/Caches/hasishot-build"
git add Resources/Info.plist windows/HasiShot.App/HasiShot.App.csproj windows/installer/HasiShot.iss windows/HasiShot.App/app.manifest
git commit -q -m "chore: version $VERSION"
git push -u origin "$BRANCH"
gh pr create --repo "$REPO" --base main --head "$BRANCH" --title "Release HasiShot $VERSION" --body "$NOTE"

echo "After merging the pull request with a noreply identity, update main and run:"
echo "  git switch main && git pull --ff-only origin main"
echo "  scripts/release.sh --tag $VERSION"
