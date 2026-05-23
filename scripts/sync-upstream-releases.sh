#!/usr/bin/env bash
set -euo pipefail

TARGET_REPO="${TARGET_REPO:-KUAILESHANGWEI/streambert}"
STREAMBERT_SOURCE_REPO="${STREAMBERT_SOURCE_REPO:-truelockmc/streambert}"
DOWNLOADER_SOURCE_REPO="${DOWNLOADER_SOURCE_REPO:-truelockmc/vid-dl-cli-only}"
DOWNLOADER_TARGET_TAG="${DOWNLOADER_TARGET_TAG:-vid-dl-cli-only-latest}"

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

rewrite_body() {
  perl -0pe \
    's#truelockmc/streambert#KUAILESHANGWEI/streambert#g; s#https://github\.com/truelockmc/streambert#https://github.com/KUAILESHANGWEI/streambert#g; s#https://github\.com/truelockmc/vid-dl-cli-only#https://github.com/KUAILESHANGWEI/streambert/releases/tag/vid-dl-cli-only-latest#g; s#^\* Streambert has a Codeberg mirror now .*\n##mg; s#^\* Streambert is now available for arch users on the AUR .*\n##mg'
}

ensure_release() {
  local tag="$1"
  local name="$2"
  local notes_file="$3"
  local prerelease_flag="$4"

  if gh release view "$tag" --repo "$TARGET_REPO" >/dev/null 2>&1; then
    gh release edit "$tag" --repo "$TARGET_REPO" --title "$name" --notes-file "$notes_file" $prerelease_flag
  else
    gh release create "$tag" --repo "$TARGET_REPO" --title "$name" --notes-file "$notes_file" $prerelease_flag
  fi
}

sync_release_assets() {
  local source_repo="$1"
  local source_tag="$2"
  local target_tag="$3"
  local target_name="$4"
  local notes_file="$5"
  local prerelease_flag="$6"
  local asset_dir="$tmpdir/assets-$target_tag"

  mkdir -p "$asset_dir"
  ensure_release "$target_tag" "$target_name" "$notes_file" "$prerelease_flag"

  gh release view "$target_tag" --repo "$TARGET_REPO" --json assets --jq '.assets[].name' > "$tmpdir/existing-assets-$target_tag.txt" 2>/dev/null || true
  while IFS= read -r asset; do
    [[ -z "$asset" ]] && continue
    gh release delete-asset "$target_tag" "$asset" --repo "$TARGET_REPO" --yes
  done < "$tmpdir/existing-assets-$target_tag.txt"

  gh release download "$source_tag" --repo "$source_repo" --dir "$asset_dir" --clobber

  shopt -s nullglob
  local files=("$asset_dir"/*)
  if ((${#files[@]})); then
    gh release upload "$target_tag" "${files[@]}" --repo "$TARGET_REPO" --clobber
  fi
}

streambert_json="$tmpdir/streambert-release.json"
gh release view --repo "$STREAMBERT_SOURCE_REPO" --json tagName,name,isPrerelease,body > "$streambert_json"
streambert_tag="$(gh release view --repo "$STREAMBERT_SOURCE_REPO" --json tagName --jq '.tagName')"
streambert_name="$(gh release view "$streambert_tag" --repo "$STREAMBERT_SOURCE_REPO" --json name --jq '.name')"
streambert_prerelease="$(gh release view "$streambert_tag" --repo "$STREAMBERT_SOURCE_REPO" --json isPrerelease --jq '.isPrerelease')"
streambert_prerelease_flag=""
if [[ "$streambert_prerelease" == "true" ]]; then
  streambert_prerelease_flag="--prerelease"
fi
gh release view "$streambert_tag" --repo "$STREAMBERT_SOURCE_REPO" --json body --jq '.body' | rewrite_body > "$tmpdir/streambert-notes.md"
sync_release_assets "$STREAMBERT_SOURCE_REPO" "$streambert_tag" "$streambert_tag" "$streambert_name" "$tmpdir/streambert-notes.md" "$streambert_prerelease_flag"

downloader_tag="$(gh release view --repo "$DOWNLOADER_SOURCE_REPO" --json tagName --jq '.tagName')"
downloader_name="$(gh release view "$downloader_tag" --repo "$DOWNLOADER_SOURCE_REPO" --json name --jq '.name')"
{
  printf 'Mirrored video downloader assets from `%s@%s` for Streambert offline resilience.\n\n' "$DOWNLOADER_SOURCE_REPO" "$downloader_tag"
  gh release view "$downloader_tag" --repo "$DOWNLOADER_SOURCE_REPO" --json body --jq '.body' | rewrite_body
} > "$tmpdir/downloader-notes.md"
sync_release_assets "$DOWNLOADER_SOURCE_REPO" "$downloader_tag" "$DOWNLOADER_TARGET_TAG" "$downloader_name" "$tmpdir/downloader-notes.md" "--prerelease"
