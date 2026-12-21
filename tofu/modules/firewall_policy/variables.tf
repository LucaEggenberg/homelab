variable "site" {
  type        = string
  description = "unifi site name"
  default     = "default"
}

variable "name" {
  type        = string
  description = "policy name"
}

variable "action" {
  type        = string
  description = "action: ALLOW, BLOCK or REJECT"
}

variable "enabled" {
  type    = bool
  default = true
}

variable "logging" {
  type    = bool
  default = false
}

variable "protocol" {
  type    = string
  default = null
}

variable "ip_version" {
  type        = string
  description = "ip version (IPV4, IPV6 or BOTH)"
  default     = "BOTH"
}

variable "create_allow_respond" {
  type    = bool
  default = false
}

variable "src" {
  type = object({
    zone_id            = string
    matching_target    = string
    ip_group_id        = optional(string)
    ips                = optional(list(string))
    network_ids        = optional(list(string))
    port_matching_type = optional(string)
    port_group_id      = optional(string)
    port               = optional(number)
  })
}

variable "dst" {
  type = object({
    zone_id            = string
    matching_target    = string
    ip_group_id        = optional(string)
    ips                = optional(list(string))
    network_ids        = optional(list(string))
    web_domains        = optional(list(string))
    port_matching_type = optional(string)
    port_group_id      = optional(string)
    port               = optional(number)
  })
}

variable "replacement_trigger" {
  type    = list(string)
  default = []
}