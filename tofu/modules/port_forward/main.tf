terraform {
  required_providers {
    unifi = {
      source  = "ubiquiti-community/unifi"
      version = "~>0.70"
    }
  }
}

resource "unifi_port_forward" "this" {
  name     = var.name
  protocol = var.protocol

  wan = {
    interface = "wan"
    port      = var.port
  }

  forward = {
    ip   = var.destination_ip
    port = var.port
  }

  source_limiting = var.source_ip != null ? {
    enabled = true
    type    = "ip"
    ip      = var.source_ip
  } : null
}