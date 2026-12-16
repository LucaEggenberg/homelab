terraform {
  required_providers {
    unifi = {
      source = "ubiquiti-community/unifi"
      version = "~>0.70"
    }
  }
}

resource "unifi_client" "this" {
    mac                    = var.mac
    name                   = var.name
    fixed_ip               = var.ip
    blocked                = false
    skip_forget_on_destroy = true
    allow_existing         = true
}