terraform {
  required_providers {
    unifi = {
      source = "ubiquiti-community/unifi"
      version = "~>0.70"
    }
  }
}

resource "unifi_network" "this" {
  name          = var.name
  site          = var.site
  purpose       = "corporate"
  subnet        = var.subnet
  vlan          = var.vlan_id
  multicast_dns = var.multicast_dns
  igmp_snooping = false

  dhcp_server = {
    enabled   = true
    leasetime = "86400s"
    start     = var.dhcp_start
    stop      = var.dhcp_stop
    dns       = {
      enabled = length(var.dhcp_dns) > 0
      servers = var.dhcp_dns
    }
  }

  ipv6 = {
    interface_type = "none"
  }

  lifecycle {
    prevent_destroy = true
    ignore_changes  = all
  }
}