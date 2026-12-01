# Analyzer d'acces EXTERNE, perimetre = ce compte.
# Gratuit : type "ACCOUNT".
# /!\ Ne pas confondre avec "ACCOUNT_UNUSED_ACCESS" (acces inutilises),
# qui est FACTURE par role ou utilisateur analyse et par mois.
#
# Regional : il couvre les ressources d'eu-west-3 et les roles IAM (globaux).
# Un bucket cree dans une autre region echapperait a cet analyzer.
#
# Resultat ATTENDU apres apply : un finding actif sur zt-github-terraform-plan
# (confiance accordee a des jetons federes GitHub, donc exterieurs au compte).
# Il n'est volontairement pas archive automatiquement : une exception se
# revoit, elle ne se masque pas.
resource "aws_accessanalyzer_analyzer" "account" {
  analyzer_name = "zt-account-external-access"
  type          = "ACCOUNT"
}
