terraform {
  required_providers {
    unifi = {
      source  = "ubiquiti-community/unifi"
      version = "~>0.70"
    }
  }
}

resource "unifi_firewall_policy" "this" {
  site                 = var.site
  name                 = var.name
  action               = var.action
  enabled              = var.enabled
  logging              = var.logging
  protocol             = var.protocol
  ip_version           = var.ip_version
  create_allow_respond = var.create_allow_respond
  source               = var.src
  destination          = var.dst
}