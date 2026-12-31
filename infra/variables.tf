variable "location" {
  type    = string
  default = "eastus"
}

variable "acr_name" {
  type        = string
  description = "Globally unique registry name"

  validation {
    condition     = can(regex("^[a-z0-9]{5,50}$", var.acr_name))
    error_message = "Use 5 to 50 lowercase letters and numbers."
  }
}

variable "github_subject" {
  type        = string
  description = "The exact sub claim GitHub sends for the main branch"

  validation {
    condition     = can(regex("^repo:.+:ref:refs/heads/main$", var.github_subject))
    error_message = "Must start with repo: and end with :ref:refs/heads/main"
  }
}
