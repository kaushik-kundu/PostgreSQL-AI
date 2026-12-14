# Copyright © 2025, 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl/

output "psql_admin_secret_ocid" {
  description = "OCID of the generated PostgreSQL administrator secret in Vault."
  value       = oci_vault_secret.psql_admin.id
}

output "psql_admin_secret_version" {
  description = "Pinned version of the administrator secret used to create PostgreSQL."
  value       = local.psql_admin_secret_version
}

data "oci_psql_db_system_connection_detail" "workshop" {
  db_system_id = oci_psql_db_system.psql_inst_1.id
}

output "postgres_app_env" {
  description = "Nonsecret connection settings for the private VM application."
  value = {
    DB_HOST    = data.oci_psql_db_system_connection_detail.workshop.primary_db_endpoint[0].fqdn
    DB_PORT    = tostring(data.oci_psql_db_system_connection_detail.workshop.primary_db_endpoint[0].port)
    DB_NAME    = "postgres"
    DB_USER    = var.psql_admin
    DB_SSLMODE = "verify-full"
  }
}

output "postgres_private_ip" {
  value = oci_psql_db_system.psql_inst_1.network_details[0].primary_db_endpoint_private_ip
}
