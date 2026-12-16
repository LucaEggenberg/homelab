terraform {
  required_providers {
    unifi = {
      source = "ubiquiti-community/unifi"
      version = "~>0.70"
    }
  }
}

resource "unifi_firewall_group" "this" {
    name    = var.name
    site    = var.site
    type    = var.type
    members = var.members
}