# PostgreSQL workshop stack

This stack creates an OCI Database with PostgreSQL DB System, an optional PostgreSQL configuration, and a Vault secret for the generated administrator password. With `app_create_vm` enabled, it also launches the app VM from the supplied image, configures the desktop, and creates the required IAM grants. LiveLabs manages networking separately. See the [deployment runbook](../DEPLOYMENT.md#6-build-the-image-and-wire-up-the-green-button) for app VM inputs and launch tests.

Until LiveLabs access is available, an operator can create the equivalent private network in our test tenancy using [the separate network stack](../oci_workshop_network_tf_stack/README.md). Copy its subnet and NSG outputs into this stack's inputs.

## PostgreSQL inputs supplied by the provisioning operator

| Input | Value |
| --- | --- |
| `compartment_ocid` | Assigned attendee compartment for the database and configuration |
| `region` | Assigned workshop region; defaults to `us-chicago-1` |
| `psql_admin` | Database administrator username. Defaults to `postgres`. |
| `psql_admin_vault_ocid` | Required OCID of the existing Vault. |
| `psql_admin_key_ocid` | Required OCID of the existing Vault encryption key. |
| `psql_subnet_ocid` | Existing private subnet OCID supplied by LiveLabs; required |
| `psql_nsg_ocids` | Existing PostgreSQL NSG OCIDs supplied by LiveLabs; defaults to `[]` |

The subnet and NSGs can be in another compartment. Supply their OCIDs directly; no network compartment or VCN OCID is required by this stack. The NSGs must be in the subnet's VCN. The provisioning identity needs permission to use those resources in their owning compartment and to create PostgreSQL resources in the reservation compartment.

Leave `psql_nsg_ocids` empty only when LiveLabs confirms that subnet security lists provide the required rules. This stack does not create or change any network security rules.

## Network requirements for LiveLabs

- An IPv4-only private subnet in the workshop region, with enough available addresses for concurrent databases and any Bastion endpoints.
- A Service Gateway, route table, and security rules providing required OCI service access without external internet egress.
- Private TCP 5432 from the app VM to PostgreSQL. Use the application NSG as the source of the database ingress rule so VM replacements can connect without a new IP-based rule.
- The approved noVNC ingress and connectivity from the app VM to OCI authentication, Secrets, and GenAI endpoints.

Use a separately managed Bastion tunnel for operator tests against a private app VM. The Green Button reservation delivers the noVNC link to attendees directly.

## Vault-backed provisioning test

Use a fresh stack in the test tenancy. Supply the Vault and its existing encryption key as stack variables. For local Terraform, you can use a variable file outside the Git checkout and pass it with `-var-file`. For Resource Manager, supply the same values in the stack configuration.

```hcl
psql_admin_vault_ocid = "ocid1.vault.oc1..."
psql_admin_key_ocid   = "ocid1.key.oc1..."
```

Terraform creates a reservation secret in `compartment_ocid` using the existing Vault and key. OCI generates the password. Terraform passes only the new secret's OCID and version to PostgreSQL and outputs those references as `psql_admin_secret_ocid` and `psql_admin_secret_version`. Review the plan for one new secret and one new DB System. After applying, an authorized operator can use the referenced secret version to verify TLS login to the new database from the private VM. This tests DB administrator provisioning. With the app VM enabled, the launcher retrieves the selected password from Vault using the VM's instance principal. A separate application role, when used, must already exist.

The provisioning identity needs access to create and clean up the reservation secret, use the approved Vault and encryption key, and provision a DB System using the secret. See [Vault IAM](https://docs.oracle.com/en-us/iaas/Content/Identity/policyreference/keypolicyreference.htm) and [PostgreSQL IAM](https://docs.oracle.com/en-us/iaas/Content/postgresql/policies.htm). On destroy, Terraform schedules deletion of the reservation secret. The existing Vault and key are only inputs.

## Provisioning and cleanup

Upload this folder as a **new** Resource Manager stack, supply the inputs above, and run Plan followed by Apply. Use `postgres_app_env` for the app's direct connection settings. Retrieve the password from Vault using `psql_admin_secret_ocid` and `psql_admin_secret_version`, and download the CA certificate from the database's connection details. The stack also provides `postgres_private_ip` and `psql_configuration_id`.

Destroy removes the resources created by the stack, including the DB System, optional app VM, and any stack-managed IAM resources. The existing network, Vault, key, PostgreSQL configuration, and any separately managed Bastion remain available.

Do not apply this revision directly to an older stack that created its own network and Bastion. Removing those resource definitions can propose deleting them, and changing the subnet can require database replacement. Review any migration separately; this change does not migrate an existing database.

The private smoke test passed. The Green Button workflow still needs validation on the LiveLabs network with the reservation identity, the pre-provisioned network rules, and the attendee-facing noVNC link.
