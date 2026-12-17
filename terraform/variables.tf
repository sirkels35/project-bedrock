
variable "use_emulator" {
  description = "Use the local AWS Emulator for Terraform rehearsal"
  type        = bool
  default     = false
}

variable "github_repo" {
  description = "GitHub repository (owner/name) allowed to assume the bedrock-github-actions role"
  type        = string
  default     = "sirkels35/project-bedrock"
}

variable "budget_email" {
  description = "Email address that receives the bedrock-budget 80% actual-spend alert"
  type        = string
  default     = "sirkels35@gmail.com"
}
