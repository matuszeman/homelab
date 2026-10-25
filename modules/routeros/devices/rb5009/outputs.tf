output "interfaces" {
  description = "Native hardware interfaces on RB5009UG+S+IN"
  value = {
    ether1       = "ether1" # 2.5 GbE
    ether2       = "ether2"
    ether3       = "ether3"
    ether4       = "ether4"
    ether5       = "ether5"
    ether6       = "ether6"
    ether7       = "ether7"
    ether8       = "ether8"
    sfp-sfpplus1 = "sfp-sfpplus1" # 10G SFP+
  }
}
