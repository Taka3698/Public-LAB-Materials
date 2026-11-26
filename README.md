# Hybrid Multi-Cloud VPN Lab

Cisco CML 上のルーター（R2）を CPE にして、OCI と AWS の両方へ Site-to-Site IPsec VPN（BGP）を張る検証環境の Terraform コードです。

| ディレクトリ | 内容 |
|---|---|
| [`Multi-Cloud_VPN-Lab_oci`](Multi-Cloud_VPN-Lab_oci/) | OCI（ap-tokyo-1）：VCN、DRG、IPsec 接続、DRG 上の移行用 NAT、Oracle Linux サーバ、VCN フローログ |
| [`Multi-Cloud_VPN-Lab_aws`](Multi-Cloud_VPN-Lab_aws/) | AWS（ap-southeast-2）：VPC、VGW、Site-to-Site VPN、Amazon Linux サーバ。コンソールでの手順書付き |
| [`Multi-Cloud_VPN-Lab_cml`](Multi-Cloud_VPN-Lab_cml/) | CML：ラボ定義（YAML）と R1 / R2 の running-config（事前共有キーなどは `<...>` に置き換え済み） |

## 使う前に
- `home_public_ip`（自宅のグローバルIP）は必須の変数です。`terraform.tfvars.example` を `terraform.tfvars` にコピーして設定してください。例の `203.0.113.10` はドキュメント用のアドレスです。
- OCI は `tenancy_ocid` と `compartment_ocid` も必要です。
- `terraform.tfstate` と `terraform output -raw r2_config` / `r2_aws_config` の出力には IPsec の事前共有キーが含まれます。公開しないでください。
- AWS の Site-to-Site VPN 接続は時間課金です。使わないときは `vpn_enabled = false` か `terraform destroy` で削除してください。
