# cml-vpn-lab

Cisco CML（Free 版 2.10）上のラボです。R2 が CPE になり、OCI と AWS へ IPsec VPN（BGP）を張ります。

```
ubuntu1 (192.168.1.10) ─ R1 (AS65001) ═ R2 (AS65002) ─ desktop1 (192.168.2.100)
                                         ├─ e0/2 ─ ext-conn2 (NAT)    ═ OCI (Tunnel1/2)
                                         └─ e0/3 ─ ext-conn3 (bridge) ═ AWS (Tunnel3/4)
```

| ファイル | 内容 |
|---|---|
| `Hybrid_Multi-Cloud_VPN-Lab.yaml` | CML のラボ定義（ノード、リンク、注釈、初期設定）。CML の **Import** で読み込めます |
| `configs/R1.cfg` | R1 の running-config |
| `configs/R2.cfg` | R2 の running-config（IPsec、BGP、NAT、IP SLA、EEM） |

## 使う前に
- ラボの YAML に入っている R1/R2 の設定は、ラボを作った時点の初期設定（BGP まで）です。VPN などの設定は `configs/` と Terraform の出力（`r2_config` / `r2_aws_config`）で入れてください。
- ubuntu1 の `user-data` のパスワードは `CHANGE_ME` にしてあります。インポートする前に自分で決めた値に変えてください。
- R2 の事前共有キー、自宅のグローバル IP、OCI/AWS のトンネルのエンドポイントは `<...>` に置き換えてあります。実際の値は Terraform の出力から取ってください。
