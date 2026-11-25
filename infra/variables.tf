variable "region" {
  type    = string
  default = "us-east-2"
}

variable "github_repo" {
  description = "owner/repo allowed to deploy."
  type        = string
  default     = "jasonroland-tech/aws-cicd-oidc"
}

variable "github_environment" {
  description = "Only jobs running in this GitHub environment (which requires approval) can assume the deploy role."
  type        = string
  default     = "dev"
}

variable "cluster_name" {
  type    = string
  default = "lakeview-dev"
}

variable "service_name" {
  type    = string
  default = "patient-portal"
}
