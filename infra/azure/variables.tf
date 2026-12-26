variable "location" {
  type    = string
  default = "spaincentral"
}

variable "name" {
  description = "Prefix of every resource. Lower case, no hyphens: storage and registry names require it."
  type        = string
  default     = "resilient"
  validation {
    condition     = can(regex("^[a-z0-9]{3,12}$", var.name))
    error_message = "Between 3 and 12 lower-case letters or digits."
  }
}

variable "node_size" {
  type    = string
  default = "Standard_D2as_v5"
}

variable "node_count" {
  description = "Three, one per availability zone: PostgreSQL needs three separate nodes."
  type        = number
  default     = 3
}

variable "github_repository" {
  description = "owner/name, for the federated identity."
  type        = string
}

variable "budget_eur" {
  description = "Monthly budget. It sends warnings; it does NOT stop the spending."
  type        = number
  default     = 30
}

variable "budget_email" {
  type = string
}

variable "budget_start" {
  description = "First day of the current month, e.g. 2027-01-01T00:00:00Z"
  type        = string
}

variable "authorized_ip_ranges" {
  description = "Addresses that may reach the Kubernetes API, e.g. [\"203.0.113.4/32\"]."
  type        = list(string)
}
