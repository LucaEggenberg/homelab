variable "site" {
  type    = string
  default = "default"
}

variable "name" {
  type = string
}

variable "subnet" {
  type = string
}

variable "port" {
  type    = number
  default = 51820
}

variable "wan_interface" {
  type    = string
  default = "wan"
}

variable "dns_servers" {
  type    = list(string)
  default = []
}

variable "private_key" {
  type      = string
  sensitive = true
}

variable "peers" {
  type = map(object({
    interface_ip = string
    public_key   = string
  }))
}