# A dev cluster on AWS. State goes to an S3 bucket.
locals {
  name    = "aegis-dev"
  region  = "ap-south-1"
  backend = "s3"
}
