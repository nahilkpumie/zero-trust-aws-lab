locals {
  # ARN construit a la main pour que la boundary puisse se referencer
  # elle-meme sans dependance circulaire.
  boundary_name = "zt-permissions-boundary"
  boundary_arn  = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/${local.boundary_name}"
}

data "aws_iam_policy_document" "boundary" {
  # Plafond : seuls les services du lab. Un principal borne ne pourra JAMAIS
  # toucher EC2, Lambda, RDS..., meme avec AdministratorAccess.
  # C'est aussi un garde-fou de cout.
  # La boundary n'ACCORDE rien : elle borne ce que la politique d'identite accorde.
  statement {
    sid       = "CeilingLabServicesOnly"
    effect    = "Allow"
    actions   = ["iam:*", "s3:*", "sts:*", "access-analyzer:*"]
    resources = ["*"]
  }

  # Vecteurs classiques d'elevation de privileges IAM.
  statement {
    sid    = "DenyPrivilegeEscalation"
    effect = "Deny"
    actions = [
      "iam:CreatePolicyVersion",     # reecrire une politique existante en admin
      "iam:SetDefaultPolicyVersion", # reactiver une ancienne version plus large
      "iam:AttachUserPolicy",
      "iam:AttachGroupPolicy",
      "iam:AttachRolePolicy",
      "iam:PutUserPolicy",
      "iam:PutGroupPolicy",
      "iam:PutRolePolicy",
      "iam:AddUserToGroup",         # rejoindre un groupe admin
      "iam:UpdateAssumeRolePolicy", # se rendre assumable un role admin
      "iam:PassRole",               # confier un role puissant a un service
      "iam:CreateAccessKey",        # creer une cle pour un autre utilisateur
      "iam:CreateLoginProfile",     # donner un mot de passe a un autre utilisateur
      "iam:UpdateLoginProfile",     # changer le mot de passe d'un autre utilisateur
    ]
    resources = ["*"]
  }

  # Interdit de retirer ou de remplacer une boundary, y compris la sienne.
  statement {
    sid    = "DenyBoundaryRemoval"
    effect = "Deny"
    actions = [
      "iam:DeleteUserPermissionsBoundary",
      "iam:DeleteRolePermissionsBoundary",
      "iam:PutUserPermissionsBoundary",
      "iam:PutRolePermissionsBoundary",
    ]
    resources = ["*"]
  }

  # Interdit de modifier la boundary elle-meme.
  # CreatePolicyVersion et SetDefaultPolicyVersion sont deja refuses plus haut.
  statement {
    sid       = "DenyBoundaryTampering"
    effect    = "Deny"
    actions   = ["iam:DeletePolicy", "iam:DeletePolicyVersion"]
    resources = [local.boundary_arn]
  }
}

resource "aws_iam_policy" "boundary" {
  name        = local.boundary_name
  description = "Permission boundary du lab : plafond de droits, anti-elevation"
  policy      = data.aws_iam_policy_document.boundary.json
}

# Utilisateur de demonstration : AUCUN identifiant. Ce fichier ne declare
# volontairement ni aws_iam_access_key ni aws_iam_user_login_profile :
# pas de cle, pas de mot de passe, donc aucun moyen de se connecter.
# On le teste uniquement avec le simulateur de politiques IAM.
#
# /!\ RISQUE : cet utilisateur porte IAMFullAccess. Seule la boundary le
# neutralise. Si elle etait detachee par erreur (par un admin, la boundary
# s'empechant elle-meme d'etre retiree par un principal borne), ce compte
# deviendrait un chemin direct vers la prise de controle du compte AWS :
# il suffirait qu'un admin lui cree une cle pour qu'IAM entier soit ouvert
# (s'attacher AdministratorAccess, creer des utilisateurs, etc.).
# A detruire des que la demonstration est terminee.
resource "aws_iam_user" "boundary_test" {
  name                 = "zt-test-bounded-user"
  permissions_boundary = aws_iam_policy.boundary.arn
}

# Volontairement trop large : IAMFullAccess. La demo montre que la boundary
# l'emporte : Allow (identite) et Deny (boundary) donnent un refus.
resource "aws_iam_user_policy_attachment" "boundary_test" {
  user       = aws_iam_user.boundary_test.name
  policy_arn = "arn:aws:iam::aws:policy/IAMFullAccess"
}
