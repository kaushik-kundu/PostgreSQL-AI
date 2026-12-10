#!/usr/bin/env bash
# Copyright © 2025, 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl/

set -euo pipefail
cd "$(dirname "$0")/.."

: "${DB_HOST:?Set the private PostgreSQL endpoint FQDN}"
: "${DB_NAME:?Set the PostgreSQL database name}"
: "${DB_USER:?Set the PostgreSQL login}"
: "${DB_SSLROOTCERT:?Set the path to the PostgreSQL CA certificate}"
case "${LIVELABS_DESKTOP_SESSION:-0}" in
  1) ;;
  0) : "${BASIC_AUTH_PASSWORD:?Set a unique fallback password}" ;;
  *) echo "LIVELABS_DESKTOP_SESSION must be 0 or 1 for the VM service." >&2; exit 1 ;;
esac
: "${SECRET_KEY:?Set a unique app session key}"

if [[ ! -r "$DB_SSLROOTCERT" ]]; then
  echo "PostgreSQL CA is not readable: $DB_SSLROOTCERT" >&2
  exit 1
fi

if [[ ! -x .venv/bin/python ]]; then
  echo "Install the pinned Linux runtime and dependencies before starting the VM service." >&2
  exit 1
fi

export SEARCHAPP_LOAD_DOTENV=0
export HOST=127.0.0.1 WORKERS=1
export PORT="${PORT:-8000}" DB_PORT="${DB_PORT:-5432}" DB_SSLMODE=verify-full
export LLM_PROVIDER="${LLM_PROVIDER:-oci}" OCI_AUTH_MODE="${OCI_AUTH_MODE:-instance_principal}"
export HF_HUB_OFFLINE="${HF_HUB_OFFLINE:-1}"
unset DATABASE_URL DB_HOSTADDR

if [[ "$LLM_PROVIDER" == "oci" ]]; then
  : "${OCI_COMPARTMENT_OCID:?Set the compartment authorized for GenAI inference}"
  : "${OCI_GENAI_MODEL_ID:?Set the approved GenAI model ID}"
fi

if [[ -n "${DB_PASSWORD:-}" ]]; then
  exec .venv/bin/python -m app
fi

: "${DB_PASSWORD_SECRET_OCID:?Supply DB_PASSWORD or the app-login Vault secret OCID}"
: "${DB_PASSWORD_SECRET_VERSION:?Set the version of the app-login Vault secret}"
exec .venv/bin/python -m app.vault_start
