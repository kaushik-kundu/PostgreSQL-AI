# Copyright © 2025, 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl/

import base64
import os
import unittest
from types import SimpleNamespace
from unittest.mock import patch

from app import vault_start


class VaultStartupTests(unittest.TestCase):
    def test_loads_the_pinned_version_with_the_instance_principal(self) -> None:
        secret_id = "ocid1.vaultsecret.test"
        password = "test:password % '"
        bundle = SimpleNamespace(
            secret_bundle_content=SimpleNamespace(
                content=base64.b64encode(password.encode()).decode()
            )
        )
        with (
            patch.object(vault_start.oci.auth.signers, "InstancePrincipalsSecurityTokenSigner") as signer,
            patch.object(vault_start.oci.secrets, "SecretsClient") as client,
        ):
            signer.return_value.region = "us-chicago-1"
            client.return_value.get_secret_bundle.return_value = SimpleNamespace(data=bundle)
            self.assertEqual(vault_start.load_db_password(secret_id, "3"), password)
            client.assert_called_once_with(
                config={"region": "us-chicago-1"}, signer=signer.return_value
            )
            client.return_value.get_secret_bundle.assert_called_once_with(secret_id, version_number=3)

    def test_invalid_reference_fails_before_authentication(self) -> None:
        with patch.object(vault_start.oci.auth.signers, "InstancePrincipalsSecurityTokenSigner") as signer:
            with self.assertRaisesRegex(ValueError, "secret OCID"):
                vault_start.load_db_password("ocid1.vault.test", "1")
            with self.assertRaisesRegex(ValueError, "positive integer"):
                vault_start.load_db_password("ocid1.vaultsecret.test", "0")
            signer.assert_not_called()

    def test_sets_password_before_importing_app_main(self) -> None:
        configured = {
            "DB_PASSWORD_SECRET_OCID": "ocid1.vaultsecret.test",
            "DB_PASSWORD_SECRET_VERSION": "1",
        }
        original_import = __import__

        def check_import(name, globals=None, locals=None, fromlist=(), level=0):
            if name == "main" and fromlist == ("main",) and level == 1:
                self.assertEqual(os.environ["DB_PASSWORD"], "test-password")
                return SimpleNamespace(main=lambda: None)
            return original_import(name, globals, locals, fromlist, level)

        with (
            patch.dict(os.environ, configured, clear=True),
            patch.object(vault_start, "load_db_password", return_value="test-password"),
            patch("builtins.__import__", side_effect=check_import),
        ):
            self.assertEqual(vault_start.main(), 0)
