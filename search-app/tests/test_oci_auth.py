# Copyright © 2025, 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl/

from dataclasses import replace
import unittest
from unittest.mock import patch

from app import oci_llm


class OCIAuthTests(unittest.TestCase):
    def test_instance_principal_uses_vm_region_and_skips_user_config(self) -> None:
        settings = replace(
            oci_llm.settings, oci_auth_mode="instance_principal", oci_region=None,
            oci_config_file="unused-config", oci_genai_endpoint=None,
        )
        with (
            patch.object(oci_llm, "settings", settings),
            patch("oci.auth.signers.InstancePrincipalsSecurityTokenSigner") as make_signer,
            patch("oci.config.from_file") as from_file,
            patch("oci.generative_ai_inference.GenerativeAiInferenceClient") as make_client,
        ):
            make_signer.return_value.region = "us-chicago-1"
            self.assertEqual(
                oci_llm._build_oci_clients(), (make_client.return_value, make_signer.return_value)
            )
            make_client.assert_called_once_with(
                config={"region": "us-chicago-1"}, signer=make_signer.return_value,
                service_endpoint=None,
            )
            from_file.assert_not_called()

    def test_instance_principal_failure_does_not_fall_back_to_an_api_key(self) -> None:
        settings = replace(oci_llm.settings, oci_auth_mode="instance_principal",
                           oci_config_file="unused-config")
        with (
            patch.object(oci_llm, "settings", settings),
            patch("oci.auth.signers.InstancePrincipalsSecurityTokenSigner", side_effect=RuntimeError),
            patch("oci.config.from_file") as from_file,
            patch("oci.signer.Signer") as api_key_signer,
            self.assertLogs(oci_llm.logger, level="ERROR"),
        ):
            self.assertEqual(oci_llm._build_oci_clients(), (None, None))
            from_file.assert_not_called()
            api_key_signer.assert_not_called()

    def test_api_key_mode_preserves_local_config_file_auth(self) -> None:
        settings = replace(
            oci_llm.settings, oci_auth_mode="api_key", oci_region="us-chicago-1",
            oci_config_file="local-config", oci_config_profile="WORKSHOP", oci_genai_endpoint=None,
        )
        with (
            patch.object(oci_llm, "settings", settings),
            patch("oci.config.from_file", return_value={}) as from_file,
            patch("oci.auth.signers.InstancePrincipalsSecurityTokenSigner") as make_signer,
            patch("oci.generative_ai_inference.GenerativeAiInferenceClient") as make_client,
        ):
            self.assertEqual(oci_llm._build_oci_clients(), (make_client.return_value, None))
            from_file.assert_called_once_with("local-config", "WORKSHOP")
            make_client.assert_called_once_with(config={"region": "us-chicago-1"}, service_endpoint=None)
            make_signer.assert_not_called()
