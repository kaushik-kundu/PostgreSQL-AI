# Copyright © 2025, 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl/

"""Load the VM's PostgreSQL password before the app reads its settings."""

import base64
import binascii
import os
import sys

import oci


def load_db_password(secret_ocid: str, secret_version: str) -> str:
    if not secret_ocid.startswith("ocid1.vaultsecret.") or secret_ocid != secret_ocid.strip():
        raise ValueError("DB_PASSWORD_SECRET_OCID must be a Vault secret OCID.")
    if not secret_version.isascii() or not secret_version.isdecimal() or int(secret_version) < 1:
        raise ValueError("DB_PASSWORD_SECRET_VERSION must be a positive integer.")

    try:
        signer = oci.auth.signers.InstancePrincipalsSecurityTokenSigner()
        client = oci.secrets.SecretsClient(config={"region": signer.region}, signer=signer)
        bundle = client.get_secret_bundle(secret_ocid, version_number=int(secret_version)).data
    except oci.exceptions.ServiceError as exc:
        raise RuntimeError(f"OCI rejected the Vault password request (HTTP {exc.status}).") from None
    except Exception:
        raise RuntimeError("Could not authenticate the VM or connect to OCI Vault Secrets.") from None

    content = getattr(bundle.secret_bundle_content, "content", None)
    if not content:
        raise ValueError("The Vault secret bundle has no password content.")
    try:
        password = base64.b64decode(content, validate=True).decode("utf-8")
    except (binascii.Error, ValueError):
        raise ValueError("The Vault secret must contain a base64-encoded UTF-8 password.") from None
    if not password or "\x00" in password:
        raise ValueError("The Vault secret contains an empty or invalid password.")
    return password


def main() -> int:
    try:
        os.environ["DB_PASSWORD"] = load_db_password(
            os.environ.get("DB_PASSWORD_SECRET_OCID", ""),
            os.environ.get("DB_PASSWORD_SECRET_VERSION", ""),
        )
    except (ValueError, RuntimeError) as exc:
        print(f"Vault-backed startup failed: {exc}", file=sys.stderr)
        return 1

    # Import after DB_PASSWORD is set because app.config reads the environment on import.
    from .main import main as run_app

    run_app()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
