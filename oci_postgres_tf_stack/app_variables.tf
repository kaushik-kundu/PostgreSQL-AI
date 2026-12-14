# Copyright © 2025, 2026 Oracle and/or its affiliates.
# Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl/

variable "app_create_vm" {
  description = "Launch the app VM alongside PostgreSQL."
  type        = bool
  default     = false
  nullable    = false
}

variable "app_image_ocid" {
  description = "OCI custom image OCID for the app VM."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_subnet_ocid" {
  description = "Existing subnet OCID for the app VM."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_nsg_ocids" {
  description = "Existing network security group OCIDs for the app VM."
  type        = list(string)
  default     = []
  nullable    = false
}

variable "app_availability_domain" {
  description = "Availability domain for the app VM. Defaults to the first available domain."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_shape" {
  description = "Flexible Compute shape for the app VM."
  type        = string
  default     = "VM.Standard.E5.Flex"
  nullable    = false
}

variable "app_ocpus" {
  description = "OCPUs for the app VM."
  type        = number
  default     = 2
  nullable    = false
}

variable "app_memory_in_gbs" {
  description = "Memory in GB for the app VM."
  type        = number
  default     = 16
  nullable    = false
}

variable "app_ssh_public_key" {
  description = "Optional administrator SSH public key for the app VM."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_assign_public_ip" {
  description = "Assign a public IP to the app VM for the approved noVNC path."
  type        = bool
  default     = false
  nullable    = false
}

variable "app_novnc_public_origin" {
  description = "Optional public noVNC HTTP(S) origin, without a path or trailing slash."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_desktop_guide_url" {
  description = "LiveLabs operator setting for the workshop guide URL. Defaults to no guide tab."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_dynamic_group_ocid" {
  description = "Existing dynamic group OCID. Leave blank to create a group for the launch."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_managed_group_tag_key" {
  description = "Optional existing Namespace.Key for a Terraform-managed group. Terraform assigns the tag value."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_genai_model_id" {
  description = "Approved OCI Generative AI model ID."
  type        = string
  default     = "xai.grok-4.7"
  nullable    = false
}

variable "app_create_genai_policy" {
  description = "Create the app VM's GenAI Chat grant. Turn this off only if existing IAM already grants the VM access."
  type        = bool
  default     = true
  nullable    = false
}

variable "app_genai_compartment_ocid" {
  description = "Compartment authorized for GenAI requests. Defaults to compartment_ocid."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_use_test_admin_login" {
  description = "Connect the app as administrator of the PostgreSQL DB System created by this stack. Otherwise supply an existing application role and its Vault secret."
  type        = bool
  default     = false
  nullable    = false
}

variable "app_db_name" {
  description = "Database for the pre-provisioned app login. Defaults to postgres."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_db_username" {
  description = "Database role for a dedicated app login. Private admin mode uses psql_admin, which defaults to postgres."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_db_secret_ocid" {
  description = "Vault secret OCID for the PostgreSQL app password. Leave blank in private admin mode."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_db_secret_version" {
  description = "Pinned Vault secret version for the PostgreSQL app login."
  type        = number
  default     = 1
  nullable    = false
}

variable "app_db_secret_compartment_ocid" {
  description = "Compartment OCID containing the app login secret. Defaults to compartment_ocid."
  type        = string
  default     = ""
  nullable    = false
}

variable "app_show_advanced" {
  description = "Show operator overrides in the Resource Manager form."
  type        = bool
  default     = false
  nullable    = false
}
