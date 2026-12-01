variable "region" {
  type    = string
  default = "eu-west-3"
}

variable "github_owner" {
  type    = string
  default = "nahilkpumie"
}

variable "github_repo" {
  type    = string
  default = "zero-trust-aws-lab"
}

# Identifiants numeriques GitHub, immuables : voir le "sub" dans oidc.tf.
# Type string : ils sont concatenes tels quels et jamais calcules.
variable "github_owner_id" {
  type    = string
  default = "354371543"
}

variable "github_repo_id" {
  type    = string
  default = "1479354040"
}

locals {
  # Le bloc backend n'accepte que des litteraux : ces valeurs y sont recopiees
  # a l'identique. Les centraliser ici evite la divergence avec les droits IAM.
  state_bucket_name = "zt-lab-tfstate-${data.aws_caller_identity.current.account_id}"
  state_key         = "zero-trust-aws-lab/terraform.tfstate"
}
