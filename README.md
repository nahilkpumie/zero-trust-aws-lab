# Zero Trust AWS Lab

Lab Terraform demontrant les principes du **zero trust** sur AWS, centre sur
l'**identite**, les **droits** et la **donnee**. Aucune ressource de calcul,
aucune ressource facturee a l'heure : **cout nul**.

> Ne jamais faire confiance par defaut, toujours verifier, accorder le minimum,
> et concevoir comme si l'attaquant etait deja a l'interieur.

## Contenu

| Fichier | Role | Principe dominant |
|---|---|---|
| `oidc.tf` | Federation GitHub Actions vers role AWS, sans secret | Verifier explicitement |
| `boundary.tf` | Permission boundary anti-elevation de privileges | Moindre privilege |
| `mfa.tf` | Politique "pas de MFA, pas d'acces" | Verifier explicitement |
| `storage.tf` | Bucket de donnees prive, chiffre, TLS impose | Supposer la compromission |
| `analyzer.tf` | IAM Access Analyzer (acces externe) | Supposer la compromission |
| `state.tf` / `backend.tf` | Etat Terraform dans S3 durci, verrou natif | Supposer la compromission |
| `.github/workflows/plan.yml` | `terraform plan` en CI via OIDC, jamais d'apply | Moindre privilege |

Dans ce document, `<ACCOUNT_ID>` designe l'identifiant du compte AWS, qui
n'apparait nulle part dans le depot (voir [Depot public](#depot-public)).

---

## 1. Verifier explicitement

### Federation OIDC (`oidc.tf`, `plan.yml`)
GitHub Actions ne detient **aucune cle AWS**. A chaque execution, GitHub
signe un jeton JWT ; AWS STS verifie sa signature, puis deux conditions
en `StringEquals` (aucun joker) :
- `aud = sts.amazonaws.com` : le jeton a ete emis pour AWS ;
- `sub = repo:nahilkpumie@354371543/zero-trust-aws-lab@1479354040:ref:refs/heads/main` :
  seul ce depot et cette branche. Une PR, un fork, un tag ou une autre branche
  sont refuses. Les identifiants numeriques (proprietaire, depot) sont
  immuables : un depot renomme, ou recree par un tiers ayant recupere le
  pseudo, produit un autre `sub` et est refuse.

Les identifiants obtenus expirent apres une heure au plus. **Attaque
contree :** vol d'une cle longue duree stockee en secret CI.

### MFA obligatoire (`mfa.tf`)
La politique `zt-require-mfa` refuse toute action quand
`aws:MultiFactorAuthPresent` est faux, **sauf** l'enrolement de son propre
MFA et le changement de mot de passe. La condition est en **`BoolIfExists`** :
avec une cle d'acces longue duree, la cle de contexte est absente, et `Bool`
laisserait passer la requete. `DeactivateMFADevice` exige lui-meme le MFA.

> ⚠️ **Risque.** Cette politique n'est attachee qu'au groupe **vide**
> `zt-test-mfa-required`. Attachee a `nahil-admin`, qui utilise des cles sans
> MFA, elle bloquerait toutes ses requetes, y compris celle qui permettrait
> de la detacher. Sorties possibles : enroler un MFA virtuel en CLI (autorise
> par l'exception), ou passer par l'utilisateur root. Si l'acces root n'est
> pas maitrise, le compte devient inadministrable.

### Chiffrement declare explicitement (`storage.tf`)
S3 chiffre tout par defaut depuis 2023, mais la politique du bucket exige que
le client **declare** `x-amz-server-side-encryption: AES256`. Tout autre mode
(SSE-KMS, SSE-C) ou l'absence d'en-tete est refuse : on verifie au lieu de
se fier a un defaut.

---

## 2. Moindre privilege

### Role CI en lecture seule (`oidc.tf`)
Pas de `ReadOnlyAccess` (trop large : `s3:GetObject` sur tout le compte,
`iam:GetAccountAuthorizationDetails`). Les actions sont listees une a une et
limitees aux ressources du lab. Sur le bucket d'etat, le role peut **lire**
l'etat mais n'ecrire **que le fichier de verrou** (`.tflock`) : `plan` n'ecrit
jamais l'etat, un workflow compromis ne peut donc pas le falsifier. Aucun
`GetObject` sur le bucket de donnees : la CI ne voit jamais la donnee.

### Permission boundary (`boundary.tf`)
Les droits effectifs sont l'**intersection** de la politique d'identite et
de la boundary. La boundary `zt-permissions-boundary` :
- plafonne aux services du lab (`iam`, `s3`, `sts`, `access-analyzer`) : meme
  avec `AdministratorAccess`, pas d'EC2, de Lambda, de RDS (et donc pas de
  cout) ;
- interdit les vecteurs d'elevation : `CreatePolicyVersion`,
  `SetDefaultPolicyVersion`, `Attach*Policy`, `Put*Policy`,
  `AddUserToGroup`, `UpdateAssumeRolePolicy`, `PassRole`, `CreateAccessKey`,
  `CreateLoginProfile`, `UpdateLoginProfile` ;
- interdit de retirer ou de remplacer une boundary, et de supprimer la
  boundary elle-meme.

Elle est posee sur le role CI (defense en profondeur) et sur l'utilisateur de
demonstration `zt-test-bounded-user`.

> ⚠️ **Risque.** `zt-test-bounded-user` porte volontairement **IAMFullAccess**
> pour la demonstration. Il n'a **ni cle d'acces ni mot de passe**, donc aucun
> moyen de se connecter. Mais si la boundary etait detachee par erreur, ce
> compte deviendrait un chemin direct vers la prise de controle du compte
> AWS : il suffirait qu'on lui cree une cle. **A detruire apres la
> demonstration.**

### Chaine CI (`plan.yml`)
`GITHUB_TOKEN` reduit a `id-token: write` et `contents: read` ; actions
tierces epinglees par **SHA de commit** (un tag peut etre deplace par un
attaquant, un SHA est immuable) ; `persist-credentials: false` ; aucune
etape `apply`.

---

## 3. Supposer la compromission

### Donnee protegee en profondeur (`storage.tf`)
Blocage des acces publics (4 options), ACL desactivees
(`BucketOwnerEnforced`), TLS obligatoire (`aws:SecureTransport`), versioning
(restauration apres ecrasement ou rancongiciel), suffixe aleatoire, pas de
`force_destroy`.

### Etat Terraform durci (`state.tf`, `backend.tf`)
L'etat est l'inventaire complet de l'infrastructure : bucket **separe** de la
donnee, versionne, chiffre, prive, TLS 1.2 minimum, verrou natif S3
(`use_lockfile`, sans DynamoDB), `prevent_destroy`.

### Detection continue (`analyzer.tf`)
IAM Access Analyzer (type `ACCOUNT`, gratuit) prouve par raisonnement
automatise qu'aucune ressource n'est accessible depuis l'exterieur, sauf
celles qu'on assume. **Resultat attendu :** un finding sur
`zt-github-terraform-plan`, car sa confiance est accordee a des jetons GitHub
externes. Il est examine et juge legitime (un depot, une branche), mais pas
archive automatiquement : une exception se revoit, elle ne se masque pas.

---

## Depot public

Le depot ne contient aucun secret, et pas non plus l'identifiant du compte
AWS (non secret selon AWS, mais utile a la reconnaissance) :
- l'ARN du role et le nom du bucket d'etat sont des **variables de depot**
  GitHub (Settings > Secrets and variables > Actions > Variables) :
  - `AWS_ROLE_ARN` = `arn:aws:iam::<ACCOUNT_ID>:role/zt-github-terraform-plan`
  - `TF_STATE_BUCKET` = `zt-lab-tfstate-<ACCOUNT_ID>`
- le backend est en configuration partielle : en local, le nom du bucket est
  dans `backend.hcl`, ignore par git (`terraform init -backend-config=backend.hcl`) ;
- `mask-aws-account-id: true` masque l'identifiant dans les journaux CI,
  publics eux aussi.

Ce sont des **variables** et non des secrets : elles ne donnent rien sans un
jeton OIDC valide emis pour ce depot et cette branche.

---

## Demonstrations

```powershell
# Boundary : IAMFullAccess autorise, la boundary refuse
aws iam simulate-principal-policy `
  --policy-source-arn arn:aws:iam::<ACCOUNT_ID>:user/zt-test-bounded-user `
  --action-names iam:AttachUserPolicy iam:DeleteUserPermissionsBoundary iam:ListUsers

# Aucun identifiant sur l'utilisateur borne
aws iam list-access-keys --user-name zt-test-bounded-user
aws iam get-login-profile --user-name zt-test-bounded-user   # NoSuchEntity attendu

# Chiffrement impose : refuse, puis accepte
aws s3 cp demo.txt s3://<data_bucket_name>/                 # AccessDenied
aws s3 cp demo.txt s3://<data_bucket_name>/ --sse AES256    # OK

# Access Analyzer
aws accessanalyzer list-findings-v2 --analyzer-arn <analyzer_arn> `
  --filter '{\"status\":{\"eq\":[\"ACTIVE\"]}}'
```

---

## Amorcage du backend

Le backend S3 ne peut pas utiliser un bucket qui n'existe pas encore :
1. `state.tf` est applique seul (`apply -target`) avec un etat **local** ;
2. `backend.tf` est ajoute, puis `terraform init -migrate-state` copie l'etat
   dans S3 ;
3. on verifie (`plan` sans changement, objet present et chiffre) puis on
   supprime la copie locale.

**Demontage :** migrer l'etat en local, retirer `prevent_destroy`, vider les
versions des buckets, supprimer `zt-test-bounded-user` en priorite, puis
`terraform destroy`.

---

## Cout et choix ecartes

| Ecarte | Pourquoi | En production |
|---|---|---|
| Cle KMS geree par le client | ~1 $/mois par cle et appels factures | **Oui** : rotation, politique de cle, separation des roles (qui chiffre et qui dechiffre), journal CloudTrail de chaque usage |
| AWS Organizations et SCP | Rejoindre une organisation met fin aux credits du plan gratuit | Oui : les SCP plafonnent un compte entier, au-dessus des boundaries |
| GuardDuty, Config, Security Hub, Inspector | Factures a l'usage | Oui : detection de menaces et conformite continue |
| Access Analyzer "unused access" | Facture par role ou utilisateur analyse | Oui : traquer les droits accordes mais inutilises |
| Endpoints VPC d'interface | ~22 $/mois pour SSM | Selon l'architecture reseau |

Le chiffrement utilise **SSE-S3** (`AES256`) : la cle est geree par AWS, zero
appel KMS, et le role CI n'a besoin d'aucun droit `kms:`.

## Limites
- Analyzer regional (eu-west-3) : un bucket dans une autre region lui
  echappe.
- La boundary ne couvre pas tous les chemins d'elevation (par exemple
  `sts:AssumeRole` vers un role a la confiance trop large) : d'ou Access
  Analyzer en complement.
- Le MFA n'est demontre que sur un groupe vide ; `nahil-admin` devrait lui
  aussi avoir un MFA (gratuit), tout comme l'utilisateur root.
