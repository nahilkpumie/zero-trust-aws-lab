# Politique "pas de MFA, pas d'acces" (inspiree du modele AWS documente).
# Note : "$${aws:username}" echappe l'interpolation Terraform ; IAM recoit
# la variable de politique ${aws:username}, c'est-a-dire l'utilisateur appelant.
data "aws_iam_policy_document" "require_mfa" {
  statement {
    sid       = "AllowViewAccountInfo"
    effect    = "Allow"
    actions   = ["iam:GetAccountPasswordPolicy", "iam:ListVirtualMFADevices"]
    resources = ["*"]
  }

  statement {
    sid       = "AllowManageOwnPassword"
    effect    = "Allow"
    actions   = ["iam:ChangePassword", "iam:GetUser"]
    resources = ["arn:aws:iam::*:user/$${aws:username}"]
  }

  statement {
    sid       = "AllowCreateOwnVirtualMFA"
    effect    = "Allow"
    actions   = ["iam:CreateVirtualMFADevice"]
    resources = ["arn:aws:iam::*:mfa/*"]
  }

  statement {
    sid    = "AllowManageOwnMFA"
    effect = "Allow"
    actions = [
      "iam:EnableMFADevice",
      "iam:ListMFADevices",
      "iam:ResyncMFADevice",
      "iam:DeactivateMFADevice", # autorise ici, mais bloque sans MFA par le Deny ci-dessous
      "iam:GetMFADevice",
    ]
    resources = ["arn:aws:iam::*:user/$${aws:username}"]
  }

  # Le coeur : tout est refuse sans MFA, SAUF la liste minimale qui permet
  # de s'enroler. DeactivateMFADevice n'y figure pas : un attaquant qui n'a
  # que le mot de passe ne peut pas retirer le MFA.
  statement {
    sid    = "DenyAllExceptEnrollmentIfNoMFA"
    effect = "Deny"
    not_actions = [
      "iam:CreateVirtualMFADevice",
      "iam:EnableMFADevice",
      "iam:GetUser",
      "iam:GetMFADevice",
      "iam:ListMFADevices",
      "iam:ListVirtualMFADevices",
      "iam:ResyncMFADevice",
      "iam:ChangePassword",
      "iam:GetAccountPasswordPolicy",
      "sts:GetSessionToken",
    ]
    resources = ["*"]

    # BoolIfExists, et non Bool : c'est decisif.
    # Avec une cle d'acces longue duree (CLI, Terraform), la cle
    # aws:MultiFactorAuthPresent est ABSENTE de la requete. "Bool" ne
    # correspondrait pas et la requete passerait. "BoolIfExists" traite
    # l'absence comme "false" : la CLI sans MFA est bloquee elle aussi.
    condition {
      test     = "BoolIfExists"
      variable = "aws:MultiFactorAuthPresent"
      values   = ["false"]
    }
  }
}

resource "aws_iam_policy" "require_mfa" {
  name        = "zt-require-mfa"
  description = "Refuse tout sans MFA, sauf l'enrolement de son propre MFA"
  policy      = data.aws_iam_policy_document.require_mfa.json
}

# /!\ Groupe de test VIDE. Ne JAMAIS y ajouter nahil-admin, ni attacher
# cette politique directement a nahil-admin : il utilise des cles d'acces
# sans MFA, toutes ses requetes seraient refusees, y compris
# iam:DetachUserPolicy. Il ne pourrait plus retirer la politique qui le
# bloque ; seuls l'enrolement d'un MFA ou l'utilisateur root le sortiraient.
resource "aws_iam_group" "mfa_test" {
  name = "zt-test-mfa-required"
}

resource "aws_iam_group_policy_attachment" "mfa_test" {
  group      = aws_iam_group.mfa_test.name
  policy_arn = aws_iam_policy.require_mfa.arn
}
