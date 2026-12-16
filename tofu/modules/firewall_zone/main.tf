terraform {
  required_providers {
    unifi = {
      source = "ubiquiti-community/unifi"
      version = "~>0.70"
    }
  }
}

resource "unifi_firewall_zone" "this" {
    name     = var.name
    
    lifecycle {
      ignore_changes = [ network_ids ]
    }
}