# Copyright © 2025, 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl/

provider "oci" {
  #tenancy_ocid     = var.tenancy_ocid
  #user_ocid        = var.user_ocid
  #fingerprint      = var.fingerprint
  #private_key_path = var.private_key_path
  region = var.region
}

# IAM writes use the tenancy home region. Keep looking it up when tenancy_ocid
# is set so existing IAM resources can also be removed after the app is disabled.
data "oci_identity_region_subscriptions" "tenancy" {
  count      = var.app_create_vm || var.tenancy_ocid != "" ? 1 : 0
  tenancy_id = var.tenancy_ocid

  lifecycle {
    precondition {
      condition     = can(regex("^ocid1[.]tenancy[.][^[:space:]]+$", var.tenancy_ocid))
      error_message = "Set tenancy_ocid to the root tenancy OCID to discover the IAM home region."
    }
    postcondition {
      condition     = length([for subscription in self.region_subscriptions : subscription.region_name if subscription.is_home_region]) == 1
      error_message = "OCI did not return exactly one home region for the specified tenancy."
    }
  }
}

locals {
  iam_home_region = length(data.oci_identity_region_subscriptions.tenancy) == 0 ? var.region : one([
    for subscription in data.oci_identity_region_subscriptions.tenancy[0].region_subscriptions :
    subscription.region_name if subscription.is_home_region
  ])
}

provider "oci" {
  alias  = "home"
  region = local.iam_home_region
}
