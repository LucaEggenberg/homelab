locals {
  networks        = yamldecode(file("${path.module}/data/networks.yml"))["networks"]
  zones           = yamldecode(file("${path.module}/data/zones.yml"))["zones"]
  firewall_groups = yamldecode(file("${path.module}/data/firewall_groups.yml"))["groups"]
  vpn             = yamldecode(file("${path.module}/data/vpn.yml"))["wireguard"]

  network_ids = { for key, group_ref in module.networks : upper(key) => group_ref.id }
  zone_ids    = { for key, group_ref in module.zones : upper(key) => group_ref.id }
  group_ids   = { for key, group_ref in module.firewall_groups : upper(key) => group_ref.id }

  hosts     = yamldecode(file("${path.module}/data/hosts.yml"))["hosts"]
  hosts_map = { for s in local.hosts : s.id => s }

  firewall_policies_raw = yamldecode(file("${path.module}/data/firewall_policies.yml"))["policies"]
  firewall_policies = {
    for k, p in local.firewall_policies_raw : k => {
      name                 = p.name
      action               = p.action
      zone_pair            = "${upper(p.src.zone)}->${upper(p.dst.zone)}"
      enabled              = lookup(p, "enabled", true)
      logging              = lookup(p, "logging", false)
      protocol             = lookup(p, "protocol", null)
      ip_version           = lookup(p, "ip_version", "BOTH")
      create_allow_respond = lookup(p, "create_allow_respond", false)

      src = {
        zone_id            = local.zone_ids[upper(p.src.zone)]
        matching_target    = p.src.matching_target
        ip_group_id        = lookup(p.src, "ip_group", null) != null ? local.group_ids[upper(p.src.ip_group)] : null
        ips                = lookup(p.src, "ips", null)
        network_ids        = lookup(p.src, "networks", null) != null ? [for n in p.src.networks : local.network_ids[upper(n)]] : null
        port_matching_type = lookup(p.src, "port_matching_type", null)
        port_group_id      = lookup(p.src, "port_group", null) != null ? local.group_ids[upper(p.src.port_group)] : null
        port               = lookup(p.src, "port", null)
      }

      dst = {
        zone_id            = local.zone_ids[upper(p.dst.zone)]
        matching_target    = p.dst.matching_target
        ip_group_id        = lookup(p.dst, "ip_group", null) != null ? local.group_ids[upper(p.dst.ip_group)] : null
        ips                = lookup(p.dst, "ips", null)
        network_ids        = lookup(p.dst, "networks", null) != null ? [for n in p.dst.networks : local.network_ids[upper(n)]] : null
        web_domains        = lookup(p.dst, "web_domains", null)
        port_matching_type = lookup(p.dst, "port_matching_type", null)
        port_group_id      = lookup(p.dst, "port_group", null) != null ? local.group_ids[upper(p.dst.port_group)] : null
        port               = lookup(p.dst, "port", null)
      }
    }
  }

  allow_policies = {
    for k, v in local.firewall_policies : k => v if v.action == "ALLOW"
  }

  block_policies = {
    for k, v in local.firewall_policies : k => v if v.action != "ALLOW"
  }

  zone_pair_allow_keys = {
    for zp in distinct([for v in local.firewall_policies : v.zone_pair]) :
    zp => sort([for k, v in local.allow_policies : k if v.zone_pair == zp])
  }

  vm_templates = {
    debian = var.debian_template_name
    nixos  = var.nixos_template_name
  }

  ssh_keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPLTvjhfe4YWatJ3Y19rYj8YHGmiki5AMqDykfkFH5/f"
  ]
}

module "networks" {
  source   = "./modules/network"
  for_each = local.networks

  site          = var.unifi_site
  name          = each.value.name
  subnet        = each.value.subnet
  vlan_id       = each.value.vlan_id
  dhcp_start    = each.value.dhcp_start
  dhcp_stop     = each.value.dhcp_stop
  dhcp_dns      = lookup(each.value, "dhcp_dns", [])
  multicast_dns = lookup(each.value, "multicast_dns", false)
}

module "zones" {
  source   = "./modules/firewall_zone"
  for_each = local.zones

  name = each.value.name
}

module "firewall_groups" {
  source   = "./modules/firewall_group"
  for_each = local.firewall_groups

  site    = var.unifi_site
  name    = each.key
  type    = each.value.type
  members = each.value.members
}

module "allow_policies" {
  source     = "./modules/firewall_policy"
  for_each   = local.allow_policies
  depends_on = [module.firewall_groups]

  site                 = var.unifi_site
  name                 = each.value.name
  action               = each.value.action
  enabled              = each.value.enabled
  logging              = each.value.logging
  protocol             = each.value.protocol
  ip_version           = each.value.ip_version
  create_allow_respond = each.value.create_allow_respond
  src                  = each.value.src
  dst                  = each.value.dst
}

module "block_policies" {
  source   = "./modules/firewall_policy"
  for_each = local.block_policies
  depends_on = [
    module.firewall_groups,
    module.allow_policies
  ]

  site                 = var.unifi_site
  name                 = each.value.name
  action               = each.value.action
  enabled              = each.value.enabled
  logging              = each.value.logging
  protocol             = each.value.protocol
  ip_version           = each.value.ip_version
  create_allow_respond = each.value.create_allow_respond
  src                  = each.value.src
  dst                  = each.value.dst

  # recreate if allow policy in same zone-pair was added/removed
  replacement_trigger = lookup(local.zone_pair_allow_keys, each.value.zone_pair, [])
}

module "static_leases" {
  source = "./modules/unifi_client"

  for_each = {
    for s in local.hosts : s.id => s
    if try(lookup(s, "mac", null)) != null
  }

  mac  = each.value.mac
  name = each.value.host
  ip   = each.value.ip
}

module "wan_port_forward" {
  source = "./modules/port_forward"

  name           = "wan-https"
  protocol       = "tcp"
  port           = "443,80"
  destination_ip = local.hosts_map["kube-public"].ip
}

module "vms" {
  source = "./modules/vm"
  for_each = {
    for id, s in local.hosts_map : id => s if s.type == "virtual"
  }

  name         = each.value.host
  tags         = join(",", lookup(each.value.proxmox, "tags", ["untagged"]))
  template     = local.vm_templates[each.value.proxmox.template]
  bios         = lookup(each.value.proxmox, "bios", "seabios")
  memory       = lookup(each.value.proxmox, "memory", 1024)
  cpus         = lookup(each.value.proxmox, "cpus", 1)
  disk_size    = lookup(each.value.proxmox, "disk_size", "10G")
  storage_pool = lookup(each.value.proxmox, "storage_pool", "zfs-vm-data")
  node         = lookup(each.value.proxmox, "node", "p-prmx-1")
  pci          = lookup(each.value.proxmox, "pci", { pci_gpu = "", pci_audio = "" })
  ssh_keys     = local.ssh_keys

  network = {
    ip      = each.value.ip
    vlan_id = local.networks[each.value.proxmox.vlan].vlan_id
    gateway = local.networks[each.value.proxmox.vlan].gateway
  }
}

module "dns_records" {
  source   = "./modules/dns_record"
  for_each = local.hosts_map

  domain     = var.domain
  host_name  = each.value.host
  host_ip    = each.value.ip
  cnames     = lookup(each.value, "cnames", [])
  subdomains = lookup(each.value, "subdomains", [])
}

module "wireguard_vpn" {
  source = "./modules/wireguard_vpn"

  site          = var.unifi_site
  name          = local.vpn.name
  subnet        = local.vpn.subnet
  port          = local.vpn.port
  wan_interface = local.vpn.wan_interface
  dns_servers   = local.vpn.dns_servers
  private_key   = var.wg_server_private_key
  peers         = local.vpn.peers
}