# Copyright © 2025, 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl/

locals {
  app_manage_group      = var.app_create_vm ? var.app_dynamic_group_ocid == "" : false
  app_group_tag_key     = local.app_manage_group ? var.app_managed_group_tag_key : ""
  app_group_tag_value   = "hol2378-${random_id.psql_admin_secret.hex}"
  app_group_compartment = "instance.compartment.id = '${var.compartment_ocid}'"
  app_group_ocid        = !var.app_create_vm ? null : local.app_manage_group ? oci_identity_dynamic_group.app[0].id : var.app_dynamic_group_ocid

  # The generated credential belongs to the DB System this stack provisions.
  app_login = !var.app_create_vm ? null : var.app_use_test_admin_login ? {
    database                = "postgres"
    username                = var.psql_admin
    secret_ocid             = oci_vault_secret.psql_admin.id
    secret_version          = local.psql_admin_secret_version
    secret_compartment_ocid = var.compartment_ocid
    } : {
    database                = coalesce(var.app_db_name, "postgres")
    username                = var.app_db_username
    secret_ocid             = var.app_db_secret_ocid
    secret_version          = var.app_db_secret_version
    secret_compartment_ocid = coalesce(var.app_db_secret_compartment_ocid, var.compartment_ocid)
  }
  app_genai_compartment = var.app_create_vm ? coalesce(var.app_genai_compartment_ocid, var.compartment_ocid) : null

  app_env = !var.app_create_vm ? {} : {
    DB_HOST                    = data.oci_psql_db_system_connection_detail.workshop.primary_db_endpoint[0].fqdn
    DB_PORT                    = tostring(data.oci_psql_db_system_connection_detail.workshop.primary_db_endpoint[0].port)
    DB_NAME                    = local.app_login.database
    DB_USER                    = local.app_login.username
    DB_SSLMODE                 = "verify-full"
    DB_SSLROOTCERT             = "/etc/searchapp/postgres-ca.pem"
    DB_PASSWORD_SECRET_OCID    = local.app_login.secret_ocid
    DB_PASSWORD_SECRET_VERSION = tostring(local.app_login.secret_version)
    OCI_REGION                 = var.region
    OCI_COMPARTMENT_OCID       = local.app_genai_compartment
    OCI_GENAI_MODEL_ID         = var.app_genai_model_id
    OCI_AUTH_MODE              = "instance_principal"
    LLM_PROVIDER               = "oci"
    LIVELABS_DESKTOP_SESSION   = "1"
    STORAGE_BACKEND            = "local"
    DATA_DIR                   = "/var/lib/searchapp"
    MODEL_CACHE_DIR            = "/var/lib/searchapp/models"
    HF_HOME                    = "/var/lib/searchapp/models"
    HF_HUB_OFFLINE             = "1"
    OCR_PDF                    = "false"
    ENABLE_IMAGE_STORAGE       = "false"
    ENABLE_IMAGE_CAPTIONING    = "false"
  }

  # The connection details API supplies the certificate. Accept PEM or base64-encoded PEM.
  app_ca = !var.app_create_vm ? null : (
    startswith(trimspace(data.oci_psql_db_system_connection_detail.workshop.ca_certificate), "-----BEGIN CERTIFICATE-----")
    ? trimspace(data.oci_psql_db_system_connection_detail.workshop.ca_certificate)
    : trimspace(base64decode(data.oci_psql_db_system_connection_detail.workshop.ca_certificate))
  )

  app_cloud_config = !var.app_create_vm ? null : "#cloud-config\n${yamlencode({
    bootcmd = [
      ["/bin/bash", "-ec", <<-SCRIPT
        disable_legacy_desktop_hook() {
          if [[ -L "$1" && "$(readlink -- "$1")" == "$2" ]]; then
            unlink -- "$1"
          fi
        }
        # Keep the image's scripts on disk, but skip the hooks that fetch desktop assets.
        disable_legacy_desktop_hook /var/lib/cloud/scripts/per-instance/firstboot.sh /root/bootstrap/firstboot.sh
        disable_legacy_desktop_hook /var/lib/cloud/scripts/per-boot/eachboot.sh /root/bootstrap/eachboot.sh
      SCRIPT
      ]
    ]
    write_files = [
      {
        path        = "/etc/searchapp/postgres-ca.pem"
        permissions = "0644"
        content     = "${local.app_ca}\n"
      },
      {
        path        = "/run/searchapp.env"
        permissions = "0600"
        content     = "${join("\n", [for key, value in local.app_env : "${key}=${jsonencode(value)}"])}\n"
      },
      {
        path        = "/etc/systemd/system/searchapp.service.d/vault-retry.conf"
        permissions = "0644"
        content     = "[Unit]\nStartLimitIntervalSec=0\n"
      },
      {
        path        = "/usr/local/bin/hol2378-reset-vnc-password"
        permissions = "0755"
        content     = file("${path.module}/scripts/reset-vnc-password.sh")
      },
      {
        path        = "/etc/systemd/system/resetvncpwd.service.d/hol2378.conf"
        permissions = "0644"
        content     = <<-UNIT
          [Service]
          Type=oneshot
          User=oracle
          Group=
          Environment=HOME=/home/oracle
          ExecStart=
          ExecStart=/bin/bash /usr/local/bin/hol2378-reset-vnc-password
          RemainAfterExit=yes
          Restart=no
        UNIT
      },
      {
        path        = "/etc/systemd/system/vncserver_oracle@:1.service.d/hol2378.conf"
        permissions = "0644"
        content     = "[Unit]\nRequires=resetvncpwd.service\nAfter=resetvncpwd.service\n"
      },
      {
        path        = "/etc/systemd/system/websockify.service.d/hol2378.conf"
        permissions = "0644"
        content     = "[Unit]\nRequires=vncserver_oracle@:1.service\nAfter=vncserver_oracle@:1.service\n"
      },
      {
        path        = "/usr/local/bin/hol2378-open-workshop-app"
        permissions = "0755"
        content     = file("${path.module}/scripts/open-workshop-app.sh")
      },
      {
        path        = "/etc/xdg/autostart/hol2378-workshop.desktop"
        permissions = "0644"
        content     = <<-DESKTOP
          [Desktop Entry]
          Type=Application
          Name=Open PostgreSQL workshop
          Exec=/bin/bash /usr/local/bin/hol2378-open-workshop-app
        DESKTOP
      }
    ]
    runcmd = [
      ["/bin/bash", "-ec", <<-SCRIPT
        umask 077
        session_key="$(openssl rand -hex 32)"
        printf 'SECRET_KEY=%s\n' "$session_key" >> /run/searchapp.env
        install -o root -g root -m 0600 /run/searchapp.env /etc/searchapp/searchapp.env
        rm -f /run/searchapp.env
        systemctl daemon-reload
        systemctl enable searchapp.service
        systemctl restart --no-block searchapp.service
        # resetvncpwd and Websockify are ordered after cloud-final.
        # Queue the desktop jobs without making cloud-final wait for itself.
        systemctl --no-block restart resetvncpwd.service vncserver_oracle@:1.service websockify.service
      SCRIPT
      ]
    ]
  })}"
}

resource "random_password" "app_vnc" {
  count       = var.app_create_vm ? 1 : 0
  length      = 8 # Classic VNC authentication only uses the first eight characters.
  special     = false
  min_lower   = 1
  min_upper   = 1
  min_numeric = 1
}

resource "terraform_data" "app_boot_config" {
  count = var.app_create_vm ? 1 : 0
  input = sha256(local.app_cloud_config)
}

resource "oci_identity_dynamic_group" "app" {
  provider       = oci.home
  count          = local.app_manage_group ? 1 : 0
  compartment_id = var.tenancy_ocid
  name           = "hol2378-app-${random_id.psql_admin_secret.hex}"
  description    = "Instance principals for the HOL2378 app VM deployment."
  matching_rule = local.app_group_tag_key == "" ? local.app_group_compartment : (
    "ALL {${local.app_group_compartment}, tag.${local.app_group_tag_key}.value = '${local.app_group_tag_value}'}"
  )

  lifecycle {
    precondition {
      condition     = can(regex("^ocid1[.]compartment[.][^[:space:]]+$", var.compartment_ocid))
      error_message = "Use a child compartment for the app VM when Terraform creates the dynamic group."
    }
  }
}

resource "oci_core_instance" "app" {
  count               = var.app_create_vm ? 1 : 0
  compartment_id      = var.compartment_ocid
  availability_domain = coalesce(var.app_availability_domain, data.oci_identity_availability_domains.ads.availability_domains[0].name)
  display_name        = "hol2378-search-app"
  shape               = var.app_shape
  defined_tags = local.app_group_tag_key != "" ? {
    (local.app_group_tag_key) = local.app_group_tag_value
  } : {}

  # Create the group first. Destroy the VM before deleting its group.
  depends_on = [oci_identity_dynamic_group.app]

  shape_config {
    ocpus         = var.app_ocpus
    memory_in_gbs = var.app_memory_in_gbs
  }

  create_vnic_details {
    subnet_id        = var.app_subnet_ocid
    nsg_ids          = var.app_nsg_ocids
    assign_public_ip = var.app_assign_public_ip
  }

  source_details {
    source_type = "image"
    source_id   = var.app_image_ocid
  }

  metadata = merge({
    user_data         = base64encode(local.app_cloud_config)
    vncpwd            = random_password.app_vnc[0].result
    desktop_app1_url  = "http://127.0.0.1:8000"
    desktop_guide_url = var.app_desktop_guide_url
    }, var.app_ssh_public_key == "" ? {} : {
    ssh_authorized_keys = var.app_ssh_public_key
  })

  lifecycle {
    replace_triggered_by = [terraform_data.app_boot_config[count.index]]

    precondition {
      condition = (
        can(regex("^ocid1[.]image[.][^[:space:]]+$", var.app_image_ocid)) &&
        can(regex("^ocid1[.]subnet[.][^[:space:]]+$", var.app_subnet_ocid)) &&
        can(regex("^[[:alnum:]_.-]+$", var.app_genai_model_id)) &&
        alltrue([for id in var.app_nsg_ocids : can(regex("^ocid1[.]networksecuritygroup[.][^[:space:]]+$", id))])
      )
      error_message = "To create the app VM, supply valid app_image_ocid, app_subnet_ocid, app_genai_model_id, and any app_nsg_ocids."
    }

    precondition {
      condition = (
        var.app_dynamic_group_ocid == "" ||
        can(regex("^ocid1[.]dynamicgroup[.][^[:space:]]+$", var.app_dynamic_group_ocid))
        ) && (
        var.app_managed_group_tag_key == "" || (local.app_manage_group &&
        can(regex("^[[:alnum:]_-]+[.][[:alnum:]_-]+$", var.app_managed_group_tag_key)))
      )
      error_message = "Use app_managed_group_tag_key only when Terraform manages the group, or supply a valid existing group OCID."
    }

    precondition {
      condition = var.app_use_test_admin_login ? (
        var.app_db_name == "" &&
        var.app_db_username == "" &&
        var.app_db_secret_ocid == "" &&
        var.app_db_secret_compartment_ocid == ""
        ) : (
        (var.app_db_name == "" || can(regex("^[[:alnum:]_.-]+$", var.app_db_name))) &&
        can(regex("^[[:alnum:]_.-]+$", var.app_db_username)) &&
        can(regex("^ocid1[.]vaultsecret[.][^[:space:]]+$", var.app_db_secret_ocid)) &&
        (var.app_db_secret_compartment_ocid == "" || can(regex("^ocid1[.]compartment[.][^[:space:]]+$", var.app_db_secret_compartment_ocid))) &&
        var.app_db_secret_version >= 1 &&
        floor(var.app_db_secret_version) == var.app_db_secret_version
      )
      error_message = "Supply a pre-provisioned PostgreSQL app login and its Vault secret, or enable app_use_test_admin_login for the stack-created DB System with the app_db fields blank."
    }

    precondition {
      condition = var.app_novnc_public_origin == "" || (
        var.app_assign_public_ip &&
        can(regex("^https?://[[:alnum:].-]+(:[0-9]+)?$", var.app_novnc_public_origin))
      )
      error_message = "app_novnc_public_origin requires a public app VM and an HTTP(S) origin without a trailing slash or path."
    }

    precondition {
      condition     = startswith(local.app_ca, "-----BEGIN CERTIFICATE-----")
      error_message = "The PostgreSQL connection details did not return a PEM CA certificate."
    }
  }
}

resource "oci_identity_policy" "app_vault" {
  provider       = oci.home
  count          = var.app_create_vm ? 1 : 0
  compartment_id = local.app_login.secret_compartment_ocid
  name           = "hol2378-app-vault-${random_id.psql_admin_secret.hex}"
  description    = "Allow only the workshop VM to retrieve the specified PostgreSQL login secret."
  statements = [
    "Allow dynamic-group id ${local.app_group_ocid} to read secret-bundles in compartment id ${local.app_login.secret_compartment_ocid} where all {request.principal.id = '${oci_core_instance.app[0].id}', target.secret.id = '${local.app_login.secret_ocid}'}",
  ]
}

resource "oci_identity_policy" "app_genai" {
  provider       = oci.home
  count          = var.app_create_vm && var.app_create_genai_policy ? 1 : 0
  compartment_id = local.app_genai_compartment
  name           = "hol2378-app-genai-${random_id.psql_admin_secret.hex}"
  description    = "Allow the workshop VM to invoke OCI Generative AI Chat in the approved compartment."
  statements = [
    "Allow dynamic-group id ${local.app_group_ocid} to use generative-ai-chat in compartment id ${local.app_genai_compartment} where request.principal.id = '${oci_core_instance.app[0].id}'",
  ]
}

output "app_private_ip" {
  description = "Private app VM IP for an administrator's private noVNC tunnel."
  value       = try(oci_core_instance.app[0].private_ip, null)
}

output "app_instance_ocid" {
  description = "App VM OCID for LiveLabs and administrator diagnostics."
  value       = try(oci_core_instance.app[0].id, null)
}

output "remote_desktop" {
  description = "Per-reservation noVNC link. For a private test, forward localhost:8080 to the VM's noVNC listener first."
  sensitive   = true
  value = !var.app_create_vm ? null : format(
    "%s/vnc.html?password=%s&resize=scale&autoconnect=true&quality=9&reconnect=true",
    var.app_assign_public_ip ? coalesce(var.app_novnc_public_origin, "http://${oci_core_instance.app[0].public_ip}") : "http://127.0.0.1:8080",
    urlencode(random_password.app_vnc[0].result),
  )
}
