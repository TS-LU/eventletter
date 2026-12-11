#!/usr/bin/env bash
# Rejects images that carry a content credentials manifest (C2PA) or metadata
# that marks the image as machine generated. Run from the repository root.
set -euo pipefail

pattern='c2pa|contentauth|jumbf|content credentials|trainedAlgorithmicMedia'
status=0

while IFS= read -r -d '' file; do
  case "${file}" in
    *node_modules/*) continue ;;
  esac
  if grep -a -q -i -E "${pattern}" "${file}"; then
    echo "Image has a content credentials manifest or generator metadata: ${file}" >&2
    status=1
  fi
done < <(git ls-files -z -- '*.png' '*.jpg' '*.jpeg' '*.webp' '*.gif' '*.svg' '*.ico' '*.avif')

if [ "${status}" -eq 0 ]; then
  echo "No generator metadata found in images."
fi
exit "${status}"
