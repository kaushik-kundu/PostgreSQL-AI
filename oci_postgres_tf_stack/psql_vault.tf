# Copyright © 2025, 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl/

locals {
  # A new OCI secret starts at version 1. Keep the DB pinned to its provisioning version.
  psql_admin_secret_version = 1
}

resource "random_id" "psql_admin_secret" {
  byte_length = 8
}

resource "oci_vault_secret" "psql_admin" {
  compartment_id         = var.compartment_ocid
  vault_id               = var.psql_admin_vault_ocid
  key_id                 = var.psql_admin_key_ocid
  secret_name            = "hol2378-postgres-admin-${random_id.psql_admin_secret.hex}"
  enable_auto_generation = true

  secret_generation_context {
    generation_type     = "PASSPHRASE"
    generation_template = "SECRETS_DEFAULT_PASSWORD"
    passphrase_length   = 32
  }
}
