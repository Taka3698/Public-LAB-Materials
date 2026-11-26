# aws-vpn-lab

Site-to-Site IPsec VPN (BGP) between a Cisco CML lab and AWS (ap-southeast-2, Sydney).

```
CML: ubuntu1/desktop1 ─ R1 (AS65001) ═ R2 (AS65002, CPE)
                                         ├─ e0/2 ─ ext-conn2 (NAT)    ═ IPsec x2 + BGP ═ OCI DRG (AS31898)
                                         └─ e0/3 ─ ext-conn3 (bridge) ═ IPsec x2 + BGP ═ AWS VGW (AS64512) ─ VPC 10.20.0.0/16
```

## Layout

| Path | Contents |
|---|---|
| `terraform/network.tf` | VPC, IGW, subnet, route table (VGW route propagation), security group |
| `terraform/vpn.tf` | VGW, customer gateway (R2), VPN connection with 2 BGP tunnels (IKEv2, R2 initiates) |
| `terraform/compute.tf` | Amazon Linux 2023 test server (10.20.1.10) |
| `terraform/outputs.tf`, `r2-aws-config.tftpl` | Tunnel endpoints, server IPs, generated R2 config |

## Addressing

| Item | Value |
|---|---|
| VPC / subnet | `10.20.0.0/16` / `10.20.1.0/24`, server `10.20.1.10` (+ NAT target `10.20.1.11`) |
| R2 SNAT for AWS | `192.168.2.0/24` → `172.17.2.0/24` |
| Tunnel 1 inside | `169.254.30.0/30` (AWS `.1`, R2 `.2`) → R2 `Tunnel3` |
| Tunnel 2 inside | `169.254.30.4/30` (AWS `.5`, R2 `.6`) → R2 `Tunnel4` |
| BGP | AWS AS64512, R2 AS65002 |
| R2 WAN for AWS | `Ethernet0/3` on a new external connector (bridge, DHCP), next hop `192.168.220.2` |

## Migration scenario: 192.168.1.10 = OCI → AWS → on-prem
desktop1 always uses `192.168.1.10`. R2 picks the target with tracked static /32 routes:

| Priority | Path | Condition | NAT |
|---|---|---|---|
| 1 | Tunnel1 (AD 1) / Tunnel2 (AD 5) → OCI `10.10.1.10` | track 10 (IP SLA 10 → `10.10.1.10`) up | OCI DRG: src → `172.16.2.0/24`, dst → `10.10.1.10` |
| 2 | Tunnel3 (AD 10) / Tunnel4 (AD 15) → AWS `10.20.1.11` | track 20 (IP SLA 20 → `10.20.1.10`) up | R2: src `192.168.2.0/24` → `172.17.2.0/24`, dst `192.168.1.10` → `10.20.1.11` |
| 3 | `192.168.1.0/24` via R1 (BGP) → ubuntu1 | both tracks down | none |

- Both probes: ICMP every 5 s from Ethernet0/1, `delay down 15 up 60`.
- R2 NAT is only between Ethernet0/1 (`ip nat inside`) and Tunnel3/4 (`ip nat outside`), so it applies only
  while the AWS route is selected. OCI and R1 traffic is never translated by R2.
- `10.20.1.11` is a secondary IP of the AWS server, used only as the NAT target. The primary `10.20.1.10`
  is never translated: R2's probe, ubuntu1 ⇄ AWS and desktop1 → `10.20.1.10` work with real addresses.
- `172.17.2.0/24` is anchored on Null0 and advertised to AWS only (`TO-OCI`, `TO-R1` deny it).
- `migration_nat_enabled = false` drops the secondary IP and the SG entry, and leaves the migration
  block out of `r2_aws_config`. Pasting config does not remove what is already on R2; remove it by hand
  (`no ip route 192.168.1.10 ... Tunnel3/4`, `no track 20`, `no ip sla 20`, `no ip nat ...`).

## Usage (AWS CLI credentials)

```bash
aws sts get-caller-identity                    # confirm the account
cd terraform
cp terraform.tfvars.example terraform.tfvars   # set home_public_ip
terraform init
terraform plan -out tfplan
terraform apply tfplan
terraform output aws_tunnel_endpoints
terraform output -raw r2_aws_config            # paste into R2 (configure terminal)
```

Destroy: `terraform destroy` (the VPN connection is billed hourly).

## Notes
- `terraform.tfstate` contains the pre-shared keys. It is git-ignored; keep it private.
- R2 is behind NAT, so both tunnels use `startup_action = add`: AWS waits, R2 initiates (NAT-T, UDP 4500).
- The new ext-conn must be on a **different** network from ext-conn2 (`192.168.255.0/24`):
  R2 cannot have two interfaces in the same subnet. Bridge mode puts e0/3 on the VMware NAT (`192.168.220.0/24`).
- e0/3 takes a DHCP address but ignores the DHCP default route; only /32 host routes to the two AWS
  endpoints point at it, so the default route (and the OCI tunnels) stay on e0/2.
- R2 advertises everything it knows to AWS except `172.16.2.0/24` (prefix-list `TO-AWS`), including
  OCI's `10.10.1.0/24`. AWS ⇄ OCI therefore transits R2. The OCI side already permits `10.20.0.0/16`.
- R2-only workaround from the OCI build still applies: `no ip route-cache` on e0/0 and e0/1.
  If traffic transiting R2 between AWS and OCI is dropped, check `show ip cef switching statistics`
  and consider the same on Tunnel1-4.
