# A dev cluster on Google Cloud. State goes to a Cloud Storage bucket.
locals {
  name    = "aegis-dev"
  region  = "asia-south1"
  backend = "gcs"
}
