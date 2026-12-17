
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

variable "github_repo_ids" {
  description = "Immutable GitHub IDs (owner@id/repo@id). GitHub now puts these in the OIDC sub claim: repo:<owner>@<owner_id>/<repo>@<repo_id>:..."
  type        = string
  default     = "sirkels35@282937689/project-bedrock@1499385585"
}
