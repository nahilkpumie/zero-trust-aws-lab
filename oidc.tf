# Fournisseur OIDC GitHub.
# Pas de thumbprint_list : facultatif depuis le provider AWS 5.81. Pour GitHub,
# AWS valide le certificat via ses propres autorites de confiance et ignore
# l'empreinte : la figer serait inutile et fragile.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# Politique de confiance : QUI peut assumer le role.
data "aws_iam_policy_document" "github_trust" {
  statement {
    sid     = "GitHubMainBranchOnly"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    # Le jeton doit avoir ete emis pour STS, et pour rien d'autre.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # StringEquals et non StringLike : aucun joker. Une PR, une autre branche,
    # un tag ou un fork produisent un autre "sub" et sont refuses.
    # Forme immuable du "sub" : GitHub y joint les identifiants numeriques du
    # proprietaire et du depot (owner@id/repo@id). Un nom est reattribuable, un
    # identifiant ne l'est pas. Si le depot est renomme, ou si le pseudo est
    # libere puis recupere par un tiers qui recree un depot du meme nom, le
    # "sub" emis differe et ne peut plus assumer le role.
    # Contrepartie voulue : apres un renommage, il faut mettre a jour les
    # variables, car le nom reste lui aussi verifie.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_owner}@${var.github_owner_id}/${var.github_repo}@${var.github_repo_id}:ref:refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "github_plan" {
  name                 = "zt-github-terraform-plan"
  description          = "Assume par GitHub Actions (main uniquement) pour terraform plan"
  assume_role_policy   = data.aws_iam_policy_document.github_trust.json
  max_session_duration = 3600
  # Defense en profondeur : meme si on lui attachait AdministratorAccess,
  # le role resterait borne par la boundary (boundary.tf).
  permissions_boundary = aws_iam_policy.boundary.arn
}

# Politique de permissions : CE QUE le role peut faire.
# Lecture seule, action par action, limitee aux ressources du lab.
# Pas de ReadOnlyAccess : elle autorise s3:GetObject sur tout le compte et
# iam:GetAccountAuthorizationDetails (dump complet de l'IAM).
data "aws_iam_policy_document" "plan_readonly" {
  statement {
    sid = "IamReadForRefresh"
    actions = [
      "iam:GetOpenIDConnectProvider",
      "iam:ListOpenIDConnectProviderTags",
      "iam:GetRole",
      "iam:ListRoleTags",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
      "iam:GetRolePolicy",
      "iam:GetPolicy",
      "iam:GetPolicyVersion",
      "iam:ListPolicyVersions",
      "iam:ListPolicyTags",
      "iam:GetUser",
      "iam:ListUserTags",
      "iam:ListUserPolicies",
      "iam:ListAttachedUserPolicies",
      "iam:ListGroupsForUser",
      "iam:GetGroup",
      "iam:ListGroupPolicies",
      "iam:ListAttachedGroupPolicies",
    ]
    resources = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:*"]
  }

  # Configuration des buckets du lab (donnees + etat). Pas de GetObject ici.
  statement {
    sid = "S3BucketConfigOnly"
    actions = [
      "s3:ListBucket",
      "s3:GetBucket*",
      "s3:ListTagsForResource", # tags des buckets lus via S3 Control
      "s3:GetAccelerateConfiguration",
      "s3:GetLifecycleConfiguration",
      "s3:GetReplicationConfiguration",
      "s3:GetEncryptionConfiguration",
    ]
    resources = [
      "arn:aws:s3:::zt-lab-data-*",
      "arn:aws:s3:::${local.state_bucket_name}",
    ]
  }

  # Backend : lire l'etat, et rien d'autre dans ce bucket.
  statement {
    sid       = "StateRead"
    actions   = ["s3:GetObject"]
    resources = ["arn:aws:s3:::${local.state_bucket_name}/${local.state_key}"]
  }

  # Verrou natif S3 (use_lockfile) : plan cree puis supprime "<key>.tflock".
  # GetObject : Terraform relit le verrou (son ID) avant de le supprimer ; sans
  # ce droit, il reste en place et bloque les executions suivantes.
  # L'ecriture est limitee a CE SEUL objet : le role peut verrouiller,
  # jamais reecrire l'etat lui-meme (plan n'ecrit pas l'etat).
  statement {
    sid       = "StateLockWrite"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:aws:s3:::${local.state_bucket_name}/${local.state_key}.tflock"]
  }

  statement {
    sid = "AccessAnalyzerRead"
    actions = [
      "access-analyzer:GetAnalyzer",
      "access-analyzer:ListAnalyzers",
      "access-analyzer:ListTagsForResource",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "plan_readonly" {
  name        = "zt-terraform-plan-readonly"
  description = "Lecture minimale pour terraform plan du lab"
  policy      = data.aws_iam_policy_document.plan_readonly.json
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.github_plan.name
  policy_arn = aws_iam_policy.plan_readonly.arn
}
