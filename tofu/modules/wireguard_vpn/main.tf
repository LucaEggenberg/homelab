terraform {
  required_providers {
    unifi = {
      source  = "ubiquiti-community/unifi"
      version = "~>0.70"
    }
  }
}

resource "unifi_vpn_server" "this" {
  site    = var.site
  name    = var.name
  subnet  = var.subnet
  enabled = true

  wan = {
    interface = var.wan_interface
    ip        = "any"
  }

  dns = {
    enabled = length(var.dns_servers) > 0
    servers = var.dns_servers
  }

  wireguard = {
    port        = var.port
    private_key = var.private_key
  }
}

resource "unifi_wireguard_peer" "peers" {
  for_each = var.peers

  site         = var.site
  network_id   = unifi_vpn_server.this.id
  name         = each.key
  interface_ip = each.value.interface_ip
  public_key   = each.value.public_key
  allowed_ips  = ["${each.value.interface_ip}/32"]
}