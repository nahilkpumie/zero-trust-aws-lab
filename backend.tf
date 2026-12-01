# Backend S3 en configuration PARTIELLE : le nom du bucket d'etat contient
# l'identifiant du compte AWS, il n'est donc pas commite (depot public).
# Il est fourni a l'init :
#   - en local : terraform init -backend-config=backend.hcl  (fichier ignore par git)
#   - en CI    : -backend-config="bucket=${{ vars.TF_STATE_BUCKET }}"
# Les valeurs doivent rester identiques a local.state_bucket_name et
# local.state_key (variables.tf), qui servent aux droits IAM du role OIDC.
terraform {
  backend "s3" {
    key          = "zero-trust-aws-lab/terraform.tfstate"
    region       = "eu-west-3"
    encrypt      = true
    use_lockfile = true
  }
}
