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

locals {
  # Le bloc backend n'accepte que des litteraux : ces valeurs y sont recopiees
  # a l'identique. Les centraliser ici evite la divergence avec les droits IAM.
  state_bucket_name = "zt-lab-tfstate-${data.aws_caller_identity.current.account_id}"
  state_key         = "zero-trust-aws-lab/terraform.tfstate"
}
