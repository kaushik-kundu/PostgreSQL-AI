#!/bin/bash
# Copyright © 2025, 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl/

set -eu

[[ "$(id -un)" == oracle ]] || exit 0
app_url=http://127.0.0.1:8000
for ((attempt = 0; attempt < 120; attempt++)); do
  if curl -fs --noproxy '*' --max-time 2 --output /dev/null "$app_url/api/ready"; then
    exec xdg-open "$app_url"
  fi
  sleep 5
done
echo "The workshop app did not become ready before the desktop launch timed out." >&2
exit 1
