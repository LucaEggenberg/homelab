terraform {
  required_providers {
    unifi = {
      source  = "ubiquiti-community/unifi"
      version = "~>0.70"
    }
  }
}

resource "terraform_data" "order_trigger" {
  input = var.replacement_trigger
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

  lifecycle {
    replace_triggered_by = [terraform_data.order_trigger]
  }
}