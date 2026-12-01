# Suffixe aleatoire : nom imprevisible (pas d'enumeration de buckets par
# devinette) et pas de collision dans l'espace de noms S3 global.
resource "random_id" "data_suffix" {
  byte_length = 4
}

# Pas de force_destroy : supprimer le bucket exige de vider explicitement ses
# versions d'abord. Impossible de perdre la donnee en un seul "destroy".
resource "aws_s3_bucket" "data" {
  bucket = "zt-lab-data-${random_id.data_suffix.hex}"
}

resource "aws_s3_bucket_public_access_block" "data" {
  bucket                  = aws_s3_bucket.data.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ACL desactivees : seules les politiques IAM et de bucket decident.
resource "aws_s3_bucket_ownership_controls" "data" {
  bucket = aws_s3_bucket.data.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "data" {
  bucket = aws_s3_bucket.data.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  bucket = aws_s3_bucket.data.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256" # SSE-S3, cle geree par AWS, zero appel KMS
    }
  }
}

# Les versions anciennes expirent apres 30 jours : on garde la capacite de
# restauration sans laisser le stockage grossir.
resource "aws_s3_bucket_lifecycle_configuration" "data" {
  bucket = aws_s3_bucket.data.id
  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}

data "aws_iam_policy_document" "data" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    resources = [aws_s3_bucket.data.arn, "${aws_s3_bucket.data.arn}/*"]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  # Une seule condition couvre deux cas :
  #  - en-tete absent : un operateur NEGATIF (StringNotEquals) applique a une
  #    cle absente vaut "vrai", donc la requete est refusee ;
  #  - en-tete different d'AES256 (aws:kms, ou SSE-C, qui n'envoie pas cet
  #    en-tete) : refusee.
  # S3 chiffre deja tout par defaut ; ici on exige que le client DECLARE
  # explicitement SSE-S3 (verifier explicitement plutot que se fier au defaut).
  statement {
    sid     = "DenyPutWithoutSSES3"
    effect  = "Deny"
    actions = ["s3:PutObject"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    resources = ["${aws_s3_bucket.data.arn}/*"]
    condition {
      test     = "StringNotEquals"
      variable = "s3:x-amz-server-side-encryption"
      values   = ["AES256"]
    }
  }
}

resource "aws_s3_bucket_policy" "data" {
  bucket     = aws_s3_bucket.data.id
  policy     = data.aws_iam_policy_document.data.json
  depends_on = [aws_s3_bucket_public_access_block.data]
}

output "data_bucket_name" {
  value = aws_s3_bucket.data.bucket
}
