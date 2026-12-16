terraform {
  backend "s3" {
    bucket = "tofu-state" 
    key    = "homelab/terraform.tfstate"
    region = "garage"
    endpoints = {
      s3 = "https://api.s3.kube.eggenberg.io"
    }

    #AWS_ACCESS_KEY_ID
    #AWS_SECRET_ACCESS_KEY

    use_lockfile                = true
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    use_path_style              = true
  }
}