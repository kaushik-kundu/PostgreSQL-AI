#!/bin/bash
# Copyright © 2025, 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl/

set -euo pipefail
umask 077

password="$(curl -fsS --noproxy '*' --max-time 5 --retry 4 --retry-connrefused \
  -H 'Authorization: Bearer Oracle' \
  http://169.254.169.254/opc/v2/instance/metadata/vncpwd)"
if [[ ! "$password" =~ ^[A-Za-z0-9]{8}$ ]]; then
  echo "OCI metadata did not supply a valid LiveLabs VNC password." >&2
  exit 1
fi

mkdir -p "$HOME/.vnc"
password_file="$(mktemp "$HOME/.vnc/passwd.XXXXXX")"
trap 'rm -f -- "$password_file"' EXIT
printf '%s\n' "$password" | vncpasswd -f > "$password_file"
test -s "$password_file"
mv -f -- "$password_file" "$HOME/.vnc/passwd"
