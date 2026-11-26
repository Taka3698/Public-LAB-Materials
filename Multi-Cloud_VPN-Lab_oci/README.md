# oci-vpn-lab

Site-to-Site IPsec VPN (BGP) between a Cisco CML lab and OCI (ap-tokyo-1).

```
CML: ubuntu1/desktop1 ─ R1 (AS65001) ═ R2 (AS65002, CPE) ─ NAT ─ Internet
                                         ╚═ IPsec x2 + BGP ═ OCI DRG (AS31898) ─ VCN 10.10.0.0/16
```

## Layout

| Path | Contents |
|---|---|
| `terraform/network.tf` | VCN, IGW, DRG + attachment, route table, security list, subnet |
| `terraform/vpn.tf` | CPE, IPsec connection, 2 BGP tunnels (IKEv2, NAT-T, responder-only) |
| `terraform/compute.tf` | Oracle Linux 9 server (10.10.1.10) |
| `terraform/nat.tf` | Migration NAT on the DRG (OCI server presented as 192.168.1.10) |
| `terraform/outputs.tf`, `r2-config.tftpl` | Tunnel endpoints, server IPs, generated R2 config |

## Usage

### OCI Resource Manager
Create a stack from this repository (or a zip of `terraform/`), set `compartment_ocid`,
`ssh_public_key`, `home_public_ip`, then Plan → Apply.

### Local CLI
```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # fill in
terraform init && terraform plan && terraform apply
terraform output -raw r2_config                # paste into R2
```

## Notes
- `terraform.tfstate` contains the IPsec pre-shared keys. It is git-ignored; keep it private.
- Inside-tunnel addresses: 169.254.20.0/30 and 169.254.20.4/30 (OCI rejects 169.254.10.0-169.254.19.255, 169.254.100.0-169.254.109.255 and 169.254.192.0-169.254.201.255). The future AWS VPC is 10.20.0.0/16.

## Migration scenario (NAT on DRG + automatic fallback)
- ubuntu1 (192.168.1.10) is the on-prem server; desktop1 (192.168.2.0/24) is the client.
- DRG NAT policy on both IPsec tunnel attachments, one rule:
  src 192.168.2.0/24 -> 172.16.2.0/24, dst 192.168.1.10 -> 10.10.1.10 (the OCI server keeps its real IP).
  The OCI server sees desktop1 as 172.16.2.x; R2 advertises 172.16.2.0/24 over BGP for the replies.
- R2 decides where 192.168.1.10 goes: a static /32 into the tunnels, tracked by IP SLA
  (ICMP to 10.10.1.10 from Ethernet0/1 every 5 s, `delay down 15 up 60`).
  - OCI server reachable: desktop1 -> 192.168.1.10 = OCI server.
  - OCI server or both tunnels down: the /32 is removed, 192.168.1.0/24 via R1 wins,
    desktop1 -> 192.168.1.10 = the real ubuntu1. Failback is automatic after 60 s of success.
  - R2 ignores any 192.168.1.10/32 from OCI (`FROM-OCI`) and never passes it or
    172.16.2.0/24 to R1 (`TO-R1`).
- The rule matches source and destination, so ubuntu1 <-> 10.10.1.10 works without NAT
  (e.g. for copying data before/while migrating).
- `migration_nat_enabled = false` removes the rule, the SNAT range and the R2 tracking.
- Failover is per path, not per session: open TCP sessions break when the target changes,
  and the two servers' data must be kept in sync by the application.
