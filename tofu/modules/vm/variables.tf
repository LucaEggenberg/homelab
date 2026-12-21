variable "name" {
  type        = string
  description = "vm/host name"
}

variable "tags" {
  type        = string
  description = "vm tags, comma separated"
  default     = "untagged"
}

variable "network" {
  type = object({
    vlan_id = number
    gateway = string
    ip      = string
  })
  description = "network settings"
}

variable "node" {
  type        = string
  default     = "p-prmx-1"
  description = "name of the node"
}

variable "template" {
  type        = string
  description = "vm template id"
}

variable "memory" {
  type        = number
  default     = 1024
  description = "memory (MiB)"
}

variable "cpus" {
  type        = number
  default     = 1
  description = "number of cpu cores"
}

variable "sockets" {
  type        = number
  default     = 1
  description = "number of cpu sockets"
}

variable "disk_size" {
  type        = string
  default     = "10G"
  description = "disk size"
}

variable "storage_pool" {
  type        = string
  default     = "zfs-vm-data"
  description = "storage pool name"
}

variable "ssh_keys" {
  type        = list(string)
  description = "list of ssh public keys"
  default     = []
}

variable "bios" {
  description = "Firmware type: seabios or ovmf"
  type        = string
  default     = "seabios"
}

variable "pci" {
  type = object({
    pci_gpu   = string
    pci_audio = string
  })
  default = {
    pci_gpu   = ""
    pci_audio = ""
  }
}