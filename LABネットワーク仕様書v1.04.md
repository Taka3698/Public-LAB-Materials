# LABネットワーク仕様書 v1.00（CML / OCI / AWS）

| 項目 | 内容 |
|---|---|
| 版 | v1.04 |
| 作成日 | 2026-11-24（旧版 `network-segments.md` をもとに作成） |
| 対象 | Hybrid_Multi-Cloud_VPN-Lab（CML） |
| 関連文書 | `フェイルオーバー試験(計画_手順_結果)/`（フェイルオーバー試験の計画・実施内容・結果） |

**設定の仕様を確認するときは、この文書を正とします。** 旧版の `network-segments.md`（2026-11-08 時点）は、このリポジトリには含めていません。

## 変更履歴
| 日付 | 版 | 内容 |
|---|---|---|
| 2026-11-05 | （network-segments.md） | 初版。OCI への構築結果と R2 の設定を反映。トンネル内側のアドレスを `169.254.20.0/29` に変更。VCN フローログを追加 |
| 2026-11-08 | （network-segments.md） | AWS の設計を反映（R2 の e0/3、新しい ext-conn、AWS 向けの NAT、切り替えの優先度を OCI → AWS → オンプレに変更）。AWS は未構築 |
| 2026-11-24 | v1.00 | AWS を**シドニー（ap-southeast-2）**に構築。VPN の ON/OFF 切り替え（`vpn_enabled`）と PSK の固定を追加。R2 の NAT を route-map 方式に変更。R2 に AWS 用の設定を投入。フェイルオーバー試験を実施。運用上の備考を追加 |
| 2026-11-24 | v1.01 | AWS と OCI の間の通信が R2 で捨てられていたため、R2 の Tunnel1〜4 に `no ip route-cache` を追加（`write memory` 済み）。AWS と OCI の間の ping を双方向で確認。OCI のサーバーが固まった件（再起動で回復）を追記 |
| 2026-11-24 | v1.02 | AWS の VPN 接続を OFF にした（`vpn_enabled = false`）。R2 を再起動すると Tunnel1〜4 の `no ip route-cache` が反映されない件を追記。対策として EEM アプレットを追加 |
| 2026-11-30 | v1.03 | 公開用に、AWS の構築結果に記載していたリソース ID（VPC・サブネット・インターネットゲートウェイ・ルートテーブル・セキュリティグループ）を `xxxxxxxx` に置き換え |
| 2026-12-04 | v1.04 | AWSのリージョンをシドニーにした理由に関して、記述内容に誤りがあったので記載を修正。そのほかの運用メモ項目に修正内容を追記。内容の変更の版数更新に伴い、ファイル名のVersion数もそれに合わせて変更する運用へ変更 |

> **公開用のマスクについて**：グローバル IP は `<HOME_PUBLIC_IP>` などの記号に、AWS のリソース ID は `vpc-xxxxxxxx` などに置き換えています（実際の値ではありません）。プライベート IP（`10.x.x.x`、`172.16〜17.x.x`、`192.168.x.x`、`169.254.x.x`）は、実際に使っている値です。

## CML内
| セグメント | 用途 | 主なアドレス |
|---|---|---|
| `10.0.12.0/30` | R1とR2の間のリンク（eBGP） | R1 e0/0 `.1`、R2 e0/0 `.2` |
| `192.168.1.0/24` | R1配下のLAN（オンプレ環境） | R1 e0/1 `.1`、ubuntu1 `.10`（固定。現行のオンプレサーバ） |
| `192.168.2.0/24` | R2配下のLAN（クライアント） | R2 e0/1 `.1`、desktop1 `.100`（DHCP、プールは `.100`〜`.254`） |
| `1.1.1.1/32` | R1 Loopback0 | AS65001 |
| `2.2.2.2/32` | R2 Loopback0 | AS65002 |
| `192.168.255.0/24` | R2 e0/2とCMLのNAT（ext-conn2）の間。OCIへのトンネルとインターネットへの通信が使う | R2 e0/2 `192.168.255.222`（DHCP）、ゲートウェイ `.1` |
| `192.168.220.0/24` | R2 e0/3とext-conn3（ブリッジ）の間。AWSへのトンネルが使う | R2 e0/3 `192.168.220.130`（DHCP）、ゲートウェイ `.2`（VMwareのNAT）、CMLの管理画面 `.131` |

R2から外に出るまでの経路は次のとおりです。
- OCI向けとインターネット向け（e0/2）：R2 → CMLのNAT（`192.168.255.1`）→ VMwareのNAT（`192.168.220.0/24`、ゲートウェイ `.2`）→ Windows PC → 建物側のNAT → ISP（グローバルIP `<HOME_PUBLIC_IP>`）
- AWS向け（e0/3）：R2 → VMwareのNAT（ゲートウェイ `192.168.220.2`）→ Windows PC → 建物側のNAT → ISP（同じ `<HOME_PUBLIC_IP>`）

- ext-conn3はブリッジにしています。ext-conn2と同じNATにすると、e0/2とe0/3が同じ `192.168.255.0/24` になり、R2で設定できないためです。
- e0/3ではDHCPのデフォルトルートを受け取りません（`no ip dhcp client request router`）。AWSのエンドポイント2つへの `/32` だけを e0/3（`192.168.220.2`）に向けるので、デフォルトルート（AD 254、`192.168.255.1`）とOCIへの通信は e0/2 のままです。

### R2のインターネット向けNAT（2026-11-24 に変更）
| 項目 | 設定 |
|---|---|
| 内側 | e0/0、e0/1（`ip nat inside`） |
| 外側 | e0/2、Tunnel3、Tunnel4（`ip nat outside`） |
| インターネット向けPAT | `ip nat inside source route-map NAT-INET interface Ethernet0/2 overload` |
| route-map `NAT-INET` | `match ip address NAT-INSIDE` かつ `match interface Ethernet0/2` |
| ACL `NAT-INSIDE` | `192.168.1.0/24`、`192.168.2.0/24`、`10.0.12.0/30` |

- 以前は `ip nat inside source list NAT-INSIDE interface Ethernet0/2 overload` でした。この書き方は出口のインターフェースを限定しないので、Tunnel3/4を `ip nat outside` にすると、AWSへの通信まで `192.168.255.222` に変換されてしまいます。そのため、e0/2から出るときだけ変換するroute-map方式に変えました。
- 変更したときは `clear ip nat translation *` を実行するので、数秒だけインターネットへの通信が止まります。

## OCI（ap-tokyo-1、Terraformの初期値）
Terraformは `Multi-Cloud_VPN-Lab_oci/terraform` です。2026-11-05 にResource Managerで適用しているので、ローカルにはstateがありません。

| セグメント | 用途 |
|---|---|
| `10.10.0.0/16` | VCN |
| `10.10.1.0/24` | サーバー用サブネット（新サーバの実IPは `10.10.1.10`） |
| `169.254.20.0/30` | トンネル1の内側（OCI側 `.1`、R2側 `.2`）。R2では `Tunnel1` |
| `169.254.20.4/30` | トンネル2の内側（OCI側 `.5`、R2側 `.6`）。R2では `Tunnel2` |

- **トンネル内側のアドレスに使えない範囲:** OCIでは `169.254.10.0`〜`169.254.19.255`、`169.254.100.0`〜`169.254.109.255`、`169.254.192.0`〜`169.254.201.255` を使えません。最初は `169.254.10.0/29` にしていましたが、適用時に `Invalid IP Address. This link local address range is not supported by Oracle.` で失敗したため、2026-11-05 に `169.254.20.0/29` に変更しました。
- BGPはOCI側がAS31898、R2側がAS65002です。タイマーは既定値（キープアライブ30秒、ホールド90秒）です。
- OCIからR2へ広告される経路は `10.10.1.0/24` です（VCN全体の `/16` ではなく、サブネット単位）。
- R2がOCIへBGPで広告する経路は、`192.168.1.0/24`、`192.168.2.0/24`、`172.16.2.0/24`（NAT後の送信元）、`1.1.1.1/32`、`2.2.2.2/32`、`10.20.0.0/16`（AWS）です。`172.17.2.0/24` は `TO-OCI` で止めています。トンネルがBGPなので、`home_cidrs`（静的ルートの設定）は使われません。
- OCIのサーバーへの通信を許可する範囲（ルートテーブルとセキュリティリスト）は、`192.168.0.0/16`、`10.20.0.0/16`（AWS）、`172.16.2.0/24`（NAT後の送信元）です。

**構築結果（2026-11-05、Resource Managerのスタック）**
| 項目 | 値 |
|---|---|
| トンネル1のOCI側エンドポイント | `<OCI_TUNNEL1_IP>`（`homelab-tunnel-1`） |
| トンネル2のOCI側エンドポイント | `<OCI_TUNNEL2_IP>`（`homelab-tunnel-2`） |
| 新サーバ（`homelab-oci-server`） | 実IP `10.10.1.10`、パブリックIP `<OCI_SERVER_PUBLIC_IP>` |
| R2のIKE ID | `<HOME_PUBLIC_IP>`（グローバルIP。R2 e0/2 は `192.168.255.222` で、NAT-T（UDP 4500）で接続） |

**トンネルの設定（2026-11-24 にOCI CLIで確認）**
| 項目 | 値 |
|---|---|
| IKE | V2。フェーズ1は AES_256_CBC / SHA2_384 / GROUP20 / 28800秒 |
| IPsec | フェーズ2は AES_256_GCM、PFS GROUP20 / 3600秒 |
| 接続を始める側 | `RESPONDER_ONLY`（R2から始める） |
| NAT-T | `ENABLED` |
| DPD | `RESPOND_ONLY`、30秒 |
| 共有シークレット | Terraformの `random_password` で生成（32文字の英数字） |

- OCI CLI（WSLの `~/.local/bin/oci`）で確認できます：`oci search resource structured-search --query-text "query ipsecconnection resources"` でIPSec接続を探し、`oci network ip-sec-tunnel list --ipsc-id <ID> --all` で一覧を出します（オプション名は `--ipsc-id` です）。

**VCNフローログ（`logging.tf`）**
| 項目 | 値 |
|---|---|
| 対象 | VCN `homelab-vcn` 全体（`10.10.0.0/16` のすべてのVNIC。サブネットを増やしても自動で対象になる） |
| 記録する通信 | すべて（許可・拒否の両方、全プロトコル、間引きなし）。キャプチャフィルタ `homelab-capfilter-flow-all` で指定 |
| ログ | ロググループ `homelab-loggroup-flow` の `homelab-flowlog-vcn` |
| 保存期間 | 30日（変数 `flow_log_retention_days`、30〜180日で30日単位） |
| 無効にする | 変数 `flow_logs_enabled = false` |

- 見方：コンソールの「監視および管理」→「ロギング」→「ログ」→ `homelab-flowlog-vcn`。
- VPN越しの通信は、OCI側から見たアドレスで記録されます。desktop1は `172.16.2.100`（NAT後）、宛先は `10.10.1.10`（実IP）です。`192.168.1.10` や `192.168.2.100` では記録されません。
- DRGの中やトンネル自体（IKE/ESP）の通信は記録されません。記録されるのは、VCN内のVNICに出入りする通信だけです。

## 移行用のNAT（desktop1 → OCIの新サーバ）
| アドレス | 意味 |
|---|---|
| `192.168.1.10` | desktop1から見た新サーバのIP（ubuntu1と同じIPに見せる） |
| `10.10.1.10` | 新サーバの実IP |
| `192.168.2.0/24` | NAT前の送信元（desktop1のLAN） |
| `172.16.2.0/24` | NAT後の送信元（新サーバから見たdesktop1のLAN。desktop1は `172.16.2.100` に見える） |

**NATの設定**
- DRGの2本のIPSecトンネル接続に、NATポリシーを付けます。
- ルールは1つで、送信元 `192.168.2.0/24` → `172.16.2.0/24`、宛先 `192.168.1.10/32` → `10.10.1.10/32` です（1対1の変換）。
- 戻りの通信は、DRGが自動で逆向きに変換します。
- 送信元と宛先が両方一致したときだけ変換されるので、ubuntu1と `10.10.1.10` の間の通信は変換されず、そのまま通ります（データの移行に使えます）。

**自動切り替え（R2）**（2026-11-08 に OCI → AWS → オンプレの3段階に変更、2026-11-24 にAWSの段を構築）
| 優先度 | desktop1から `192.168.1.10` への通信の行き先 | 使われる条件 |
|---|---|---|
| 1 | R2の静的ルート `/32` でTunnel1/2へ → OCIの新サーバ（`10.10.1.10`） | track 10 がUp（OCIのサーバが応答している） |
| 2 | R2の静的ルート `/32` でTunnel3/4へ → AWSのサーバ（`10.20.1.11`） | track 10 がDownで、track 20 がUp |
| 3 | R1からの `192.168.1.0/24` へ → オンプレのubuntu1 | track 10 と track 20 が両方Down |

- 上の段が復旧すると（60秒続けて応答）、自動でその段に戻ります。
- **監視（IP SLA 10）:** R2のe0/1（`192.168.2.1`）を送信元にして、`10.10.1.10`（実IP）へ5秒ごとにpingします（タイムアウト1秒、しきい値1000ms）。切り替えは失敗が15秒続いたとき、戻すのは成功が60秒続いたときです（`delay down 15 up 60`）。
- **監視（IP SLA 20）:** 条件はIP SLA 10と同じで、宛先はAWSのサーバの `10.20.1.10`（変換されないほうのアドレス）です。
- **静的ルート（`192.168.1.10/32`）:**

| 出口 | 次のホップ | 優先度（AD） | 有効な条件 |
|---|---|---|---|
| Tunnel1（OCI） | `169.254.20.1` | 1 | track 10 |
| Tunnel2（OCI） | `169.254.20.5` | 5 | track 10 |
| Tunnel3（AWS） | `169.254.30.1` | 10 | track 20 |
| Tunnel4（AWS） | `169.254.30.5` | 15 | track 20 |

- トンネル自体が落ちたときは、そのトンネルを出口にする静的ルートがすぐに消えるので、trackを待たずに次の段に切り替わります（試験では1秒以内）。
- **BGPのフィルタ:**
  - `FROM-OCI`（OCIから受信）：OCIから来る `192.168.1.10/32` を無視します。切り替えはR2の監視だけで決めます。
  - `TO-R1`（R1へ送信）：`192.168.1.10/32`、`172.16.2.0/24`、`172.17.2.0/24`（AWS向けのNAT後の送信元）をR1に渡しません。R1は本物のubuntu1に届き続けます。
  - `TO-OCI`（OCIへ送信）：`172.17.2.0/24` をOCIに渡しません。
  - `TO-AWS`（AWSへ送信）：`172.16.2.0/24` をAWSに渡しません。
- **送信元のNAT後の範囲:** `172.16.2.0/24` はR2が `Null0` を使ってBGPで広告します。新サーバからの戻りの経路にするためで、実際のパケットはここに届きません。
- **切り替えの設定:** 変数 `migration_nat_enabled = false` にすると、NATルール、静的ルート、監視をまとめて外せます（切り戻し）。

**動作確認（2026-11-05）**
| 確認項目 | 結果 |
|---|---|
| IKEv2 / IPsec | トンネル2本とも確立 |
| BGP（`169.254.20.1` / `.5`） | 2本とも確立し、`10.10.1.0/24` を受信 |
| 監視（track 10） | Up。`192.168.1.10/32` はTunnel1経由 |
| desktop1 → `10.10.1.10` | 成功（約15ms） |
| desktop1 → `192.168.1.10`（NAT経由で新サーバ） | 成功（約15ms） |
| 切り替えの試験（2026-11-05 14:30、新サーバを停止 → 起動） | 成功。停止の約26秒後にubuntu1（R1経由）へ切り替わり、起動後は自動でOCIへ戻った |

**R2だけに入れている設定（Terraformが生成するR2用の設定には含まれない）**
- R2（IOL-XE 17.18.2）では、R2を経由する通信をCEFでIPsecトンネルへ送ると破棄されます（`show ip cef switching statistics` の `RP LES adjacency fixup` が増え、トンネルの output drops も増える）。R2自身が出す通信は通ります。
- 対策として、R2の e0/0、e0/1、**Tunnel1〜4** に `no ip route-cache` を入れています（`write memory` 済み）。R2を作り直したときやwipeしたときは、入れ直してください。
  - Tunnel1〜4 には 2026-11-24 に追加しました。追加する前は、AWS と OCI の間の通信（トンネルから入ってトンネルへ出る通信）が捨てられていました。AWS から ping を 5 回送ると、`RP LES adjacency fixup` と Tunnel1 の output drops がちょうど 5 ずつ増えていました。
  - 確認方法：`show ip cef switching statistics | include fixup` と `show interfaces TunnelN | include output drops` の数が増えなければ、正常です。
  - **R2 を再起動すると、Tunnel1〜4 の `no ip route-cache` だけが反映されません**（2026-11-24 に確認）。startup-config には入っていますが、起動後の running-config では消えています（e0/0・e0/1 は反映されます）。トンネルのインターフェースが作られる順番の関係と考えられます。再起動のあとは、`show ip interface Tunnel1 | include IP fast` が `disabled` になっているかを確認し、`enabled` なら Tunnel1〜4 に入れ直してください。
  - **対策として、R2 に EEM アプレット `TUNNEL-NO-ROUTE-CACHE` を入れています**（2026-11-24、`write memory` 済み）。起動から 90 秒後に Tunnel1〜4 へ `no ip route-cache` を入れ直し、ログに `EEM: no ip route-cache re-applied to Tunnel1-4` を残します（`@reboot` の cron イベント、maxrun 150 秒）。動いたかは `show logging | include EEM` で確認できます。再起動の直後 90 秒間は、AWS と OCI の間の通信が捨てられます。
  - **動作確認（2026-11-24）**：CML で R2 を停止・起動したところ、起動（07:52:55）の約 96 秒後（07:54:31）に `%HA_EM-6-LOG: TUNNEL-NO-ROUTE-CACHE: EEM: no ip route-cache re-applied to Tunnel1-4` が記録され、Tunnel1〜4 がすべて `IP fast switching is disabled` になった。
  - **R2 の再起動に `reload` コマンドを使わないでください。** CML 上の IOL で `reload` を実行すると、CML 側の IOL の管理プロセス（iol-runner）が `panic: runtime error: invalid memory address or nil pointer dereference` で落ち、R2 が止まったままになります。再起動は、CML の画面か CML の MCP でノードを停止（Stop）・起動（Start）してください（Wipe はしないこと。設定が消えます）。

```
event manager applet TUNNEL-NO-ROUTE-CACHE authorization bypass
 event timer cron cron-entry "@reboot" maxrun 150
 action 010 wait 90
 action 020 cli command "enable"
 action 030 cli command "configure terminal"
 action 040 cli command "interface Tunnel1"
 action 041 cli command "no ip route-cache"
 action 050 cli command "interface Tunnel2"
 action 051 cli command "no ip route-cache"
 action 060 cli command "interface Tunnel3"
 action 061 cli command "no ip route-cache"
 action 070 cli command "interface Tunnel4"
 action 071 cli command "no ip route-cache"
 action 080 cli command "end"
 action 090 syslog msg "EEM: no ip route-cache re-applied to Tunnel1-4"
```
- AWS用の事前共有鍵（keyring `AWS-KR` の `pre-shared-key`）は、R2に手で入れています（2026-11-24）。

## AWS（ap-southeast-2 シドニー、2026-11-24 構築）
Terraformは `Multi-Cloud_VPN-Lab_aws/terraform` です。AWS CLIの認証情報（WSLの `~/.aws`、IAMユーザー `terraform-lab`）を使って、ローカルで適用します。stateはローカルの `terraform.tfstate` にあります（事前共有鍵を含むので、コミットしないでください）。

| セグメント | 用途 |
|---|---|
| `10.20.0.0/16` | VPC |
| `10.20.1.0/24` | サーバー用サブネット（`ap-southeast-2a`） |
| `10.20.1.10` | サーバの実IP（1つ目のアドレス）。監視や直接のアクセスに使い、NATで変換しない |
| `10.20.1.11` | 同じサーバの2つ目のアドレス。`192.168.1.10` の変換先としてだけ使う |
| `169.254.30.0/30` | トンネル1の内側（AWS側 `.1`、R2側 `.2`）。R2では `Tunnel3` |
| `169.254.30.4/30` | トンネル2の内側（AWS側 `.5`、R2側 `.6`）。R2では `Tunnel4` |

**構築結果（2026-11-24）**
| 項目 | 値 |
|---|---|
| VPC | `vpc-xxxxxxxx` |
| サブネット | `subnet-xxxxxxxx`（`ap-southeast-2a`） |
| インターネットゲートウェイ | `igw-xxxxxxxx` |
| ルートテーブル | `rtb-xxxxxxxx`（仮想プライベートゲートウェイからの経路の伝播は有効） |
| セキュリティグループ | `sg-xxxxxxxx` |
| 仮想プライベートゲートウェイ | `vgw-xxxxxxxx`（AS64512） |
| カスタマーゲートウェイ | `cgw-xxxxxxxx`（`<HOME_PUBLIC_IP>`、AS65002） |
| VPN接続 | `vpn-xxxxxxxx`（作り直すとIDが変わる） |
| トンネル1のAWS側エンドポイント | `<AWS_TUNNEL1_IP>`（作り直すと変わる） |
| トンネル2のAWS側エンドポイント | `<AWS_TUNNEL2_IP>`（作り直すと変わる） |
| サーバ | EC2（Amazon Linux 2023、`t3.micro`）、実IP `10.20.1.10`、2つ目のアドレス `10.20.1.11`、パブリックIP `<AWS_SERVER_PUBLIC_IP>` |
| 鍵ペア | `homelab-key`（公開鍵は `%USERPROFILE%\.ssh\id_ed25519.pub`） |

- BGPはAWS側（仮想プライベートゲートウェイ）がAS64512、R2側がAS65002です。R2側のタイマーは、キープアライブ10秒、ホールド30秒です。
- カスタマーゲートウェイはR2で、IPはOCIと同じ `<HOME_PUBLIC_IP>` です。R2はNATの内側にあるので、AWSは待つだけ（`startup_action = "add"`）にして、R2から接続を始めます（NAT-T、UDP 4500）。
- **事前共有鍵はTerraformで固定しています**（`random_password.psk`。先頭が `k` の32文字の英数字）。VPN接続を作り直しても変わりません。値は `terraform output -raw r2_aws_config` で確認できます。
- 暗号の設定はOCIと同じです（IKEv2、AES-256-CBC、SHA-384、DH20、28800秒 ／ ESP AES-256-GCM、PFS DH20、3600秒）。DPDはタイムアウト30秒で `clear`（トンネルを切断）です。
- R2はAWSに、`172.16.2.0/24` 以外のすべての経路を広告します。OCIの `10.10.1.0/24` も含むので、AWSとOCIの間はR2を経由して通信できます。AWSはR2から6本の経路（`1.1.1.1/32`、`2.2.2.2/32`、`10.10.1.0/24`、`172.17.2.0/24`、`192.168.1.0/24`、`192.168.2.0/24`）を受け取ります。
- AWSのサーバへの通信を許可する範囲（セキュリティグループ）は、`192.168.0.0/16`、`10.10.0.0/16`（OCI）、`172.17.2.0/24`（NAT後の送信元）です。SSHは `<HOME_PUBLIC_IP>/32` からだけ許可します。PMTUDのためのICMPも許可しています。
- インスタンスの種類は、そのアカウントとリージョンで無料枠の対象になるものを自動で選びます。シドニーでは `t3.micro` が選ばれます（`t2.micro` は無料枠の対象外）。

**AWS向けのNAT（R2で変換）**（2026-11-24 に方式を変更）
AWSの仮想プライベートゲートウェイはNATができないので、R2で変換します。

| アドレス | 意味 |
|---|---|
| `192.168.1.10` → `10.20.1.11` | 宛先の変換（desktop1から見たAWSのサーバ）。`ip nat outside source static 10.20.1.11 192.168.1.10` |
| `192.168.2.0/24` → `172.17.2.0/24` | 送信元の変換（AWSのサーバから見たdesktop1のLAN）。アドレスプールから割り当てるので、1対1にはならない（例：`192.168.2.100` → `172.17.2.1`） |

R2の設定は次のとおりです。
```
ip access-list extended AWS-NAT-ACL
 permit ip 192.168.2.0 0.0.0.255 host 192.168.1.10
ip nat pool AWS-SNAT 172.17.2.1 172.17.2.254 prefix-length 24
route-map AWS-NAT permit 10
 match ip address AWS-NAT-ACL
 match interface Tunnel3 Tunnel4
ip nat inside source route-map AWS-NAT pool AWS-SNAT
```
- 送信元を変換するのは、**宛先が `192.168.1.10` で、出口がTunnel3/4のとき**（AWSの経路が選ばれているとき）だけです。インターネット向け（e0/2）、OCI向け（Tunnel1/2）、R1向け（e0/0）の通信は変換しません。desktop1から `10.20.1.10` へ直接アクセスする通信も変換しません。
- 2026-11-08 の設計では `ip nat inside source static network 192.168.2.0 172.17.2.0 /24` でした。この書き方は出口を限定しないので、e0/2を `ip nat outside` にしているR2では、desktop1のインターネットへの通信まで変換してしまいます。そのため、route-map方式に変えました。Terraformのテンプレート（`r2-aws-config.tftpl`）も同じ内容に直しています。
- 宛先の変換には `add-route` を付けません。付けると、優先度を決めている静的ルートを上書きしてしまうためです。
- `172.17.2.0/24` は、R2が `Null0` を使ってAWSにだけBGPで広告します。AWSのサーバからの戻りの経路にするためで、実際のパケットはここに届きません。
- 変換先を `10.20.1.10` ではなく2つ目のアドレス `10.20.1.11` にしているのは、R2がそのアドレスからの通信をすべて `192.168.1.10` に書き換えるためです。`.10` を変換しなければ、IP SLA 20の監視、ubuntu1とAWSの間の通信、desktop1から `10.20.1.10` への直接のアクセスが、実際のアドレスのまま使えます。
- 変数 `migration_nat_enabled = false` にすると、2つ目のアドレスとセキュリティグループの許可が外れ、R2用に生成する設定からもNATと切り替えの設定が消えます。R2に入っている設定は消えないので、手で `no` してください（Tunnel3/4へのルート、track 20、IP SLA 20、`ip nat inside source route-map AWS-NAT`、`ip nat outside source static`、route-map `AWS-NAT`、ACL `AWS-NAT-ACL`、プール `AWS-SNAT`）。

`172.16.2.0/24` はOCI用、`172.17.2.0/24` はAWS用です。お互いのクラウドでは使わないでください。

**動作確認（2026-11-24）**
| 確認項目 | 結果 |
|---|---|
| IKEv2 / IPsec（Tunnel3 / Tunnel4） | 2本とも確立（AWS側の表示もUP） |
| BGP（`169.254.30.1` / `.5`） | 2本とも確立し、`10.20.0.0/16` を受信。AWS側は各トンネルで6本の経路を受信 |
| 監視（track 20） | Up |
| R2（e0/1を送信元）→ `10.20.1.10` / `10.20.1.11` | 成功（約180ms） |
| desktop1 → `10.20.1.10` | 成功（約183ms） |
| desktop1 → `192.168.1.10` | 成功。OCI（Tunnel1）に届く（優先度1のまま） |
| desktop1 → インターネット（`8.8.8.8`） | 成功。`192.168.255.222` に変換される |
| フェイルオーバー試験 | 合格（下の表と `フェイルオーバー試験(計画_手順_結果)/` を参照） |
| AWSのサーバ（`10.20.1.10`）→ OCIのサーバ（`10.10.1.10`） | 成功。10/10、約200〜265ms（R2 の Tunnel1〜4 に `no ip route-cache` を入れたあと。入れる前は 0/5） |
| OCIのサーバ（`10.10.1.10`）→ AWSのサーバ（`10.20.1.10`） | 成功。5/5、約190ms（OCI のサーバを再起動したあと） |
| OCIのサーバの再起動中（2026-11-24 06:17〜06:18） | track 10 が 06:17:32 に Down、06:18:47 に Up。そのあいだ `192.168.1.10` は AWS に切り替わり、サーバが戻ると OCI に戻った（サーバの障害による切り替えを、意図せず確認できた） |

**フェイルオーバー試験の結果（2026-11-24、トンネルを順に shutdown / no shutdown）**
| 切り替え | 所要時間 | 届かなかったping（0.2秒間隔） |
|---|---|---|
| OCI Tunnel1 → Tunnel2 | 約0秒 | 0 |
| OCI → AWS Tunnel3 | 1秒未満 | 0 |
| AWS Tunnel3 → Tunnel4 | 届かない時間1.0秒（返事が約14秒滞った） | 5 |
| AWS → オンプレ（ubuntu1） | 約0.2秒 | 1 |
| オンプレ → AWS（復旧） | 約86秒 | 0 |
| AWS → OCI（復旧） | 約64秒 | 0 |

## 運用
### VPNのON/OFF（AWS）
**現在の状態：OFF（2026-11-24 07:37 UTC に VPN 接続を削除）。** 仮想プライベートゲートウェイ、カスタマーゲートウェイ、EC2 は残っています。

料金がかかるのはVPN接続だけです（1時間あたり約0.05ドル、常時つなぐと月約36ドル）。仮想プライベートゲートウェイとカスタマーゲートウェイは、置いておくだけなら無料です。使わないときは、VPN接続だけを削除します。

| 操作 | 手順 |
|---|---|
| OFF（VPN接続を削除） | `terraform.tfvars` の `vpn_enabled = false` にして、`terraform apply` |
| ON（VPN接続を作り直す） | `terraform.tfvars` の `vpn_enabled = true` にして、`terraform apply`（作成に約4〜5分） |
| 状態の確認 | `terraform output aws_tunnel_endpoints`（OFFのときは値がないので `Output "aws_tunnel_endpoints" not found` と表示される） |

- `vpn_enabled` は `terraform.tfvars` に書いておきます。`-var` で指定すると、次に普通に `apply` したときに戻ってしまうためです。
- **ONにしたあとは、R2の設定を直す必要があります。** 事前共有鍵とトンネルの内側のアドレスは変わりませんが、**AWS側のトンネルのIP（2つ）は作り直すたびに変わります。** `terraform output aws_tunnel_endpoints` で新しいIPを確認し、R2の次の箇所を書き換えてください。
  1. 静的ルート：`ip route <T1のIP> 255.255.255.255 Ethernet0/3 192.168.220.2`（T2も同じ）
  2. `crypto ikev2 keyring AWS-KR` の各peerの `address`（`pre-shared-key` はそのまま）
  3. `crypto ikev2 profile AWS-PROF` の `match identity remote address`
  4. `interface Tunnel3` / `Tunnel4` の `tunnel destination`
  - 全体は `terraform output -raw r2_aws_config` でもう一度出せます。古いIPの行は `no` で消してください。最後に `write memory` します。
- OFFのあいだは、Tunnel3/4はdown、track 20はDownになります。R2は接続を試し続けるので、`show crypto ikev2 sa` に `IN-NEG` の行が残りますが、問題ありません。`192.168.1.10` の切り替えは、OCI → オンプレの2段階になります。
- OFFにしても、EC2のパブリックIPv4（1時間あたり約0.005ドル）はかかります。完全に止めたいときは、`server_enabled = false` にするか、`terraform destroy` を使います。

### そのほかの運用メモ
- **自宅のグローバルIPが変わったとき:** `home_public_ip`（AWSとOCIの両方のTerraform）、R2の `identity local address`（`AWS-PROF` と `OCI-PROF`）、AWSのSSHの許可を直す必要があります。カスタマーゲートウェイは作り直しになります。
- **EC2へのSSH:** Windowsからは `ssh -i $env:USERPROFILE\.ssh\id_ed25519 ec2-user@<AWS_SERVER_PUBLIC_IP>` で接続します。WSLから `/mnt/c/...` の秘密鍵を使うと、権限が `0777` に見えて拒否されるので、`~/.ssh` にコピーして `chmod 600` してから使ってください。
- **AWSコンソール:** 本LABでは無料アカウント作成した際にアサインされたシドニーリージョンをそのまま利用しています。pingのTTLは180～200msecと若干長いですが、正系(利用優先度を最も高く設計)のOCIで日本の東京リージョンを利用しているため、検証も兼ねてそのまま日本以外のリージョンを利用することにしました。（2026-12-4 に記載変更）
- **R2の設定を変えたら** `write memory` で保存してください（2026-11-24 時点で保存済み）。
- **CMLのMCPで操作するとき:** `send_cli_command` は60秒で打ち切られます。待ち時間を入れるときは、55秒未満にしてください。

## 気になる点
- **`10.0.12.0/30` がOCIとAWSに広告されていません:** R2はR1とR2の間のリンクをBGPで広告していません。ルーターのアドレスを送信元にしてクラウドへpingすると、届かない可能性があります。疎通確認はubuntu1かdesktop1から行うか、R2の監視のようにe0/1を送信元にしてください。
- **将来はCML内でもアドレスの範囲を分けた方が楽です:** 許可範囲の `192.168.0.0/16` は、CMLの外側のNAT（`192.168.255.0/24` と `192.168.220.0/24`）とも重なっています。ルートの扱いで実害は出にくいですが、CML内を `192.168.0.0/22` のような範囲にまとめておくと、ルールを絞りやすくなります。
- **切り替えるとセッションが切れます:** 通信中のTCPのセッションは切れます。2台のデータの同期は、アプリ側で行う必要があります。
- **監視はpingだけです:** サーバは生きていてもサービスが止まっている場合は、切り替わりません。DRGのNATの設定ミスや故障も検知しません。AWSでも同じで、監視は `10.20.1.10` へのpingなので、R2のNATや `10.20.1.11` の設定ミスは検知しません。
- **トンネルは生きていてサーバだけが止まる障害は、試していません:** この場合はtrackによる切り替えになるので、約16〜21秒止まる見込みです（2026-11-05 のOCIの試験では約26秒）。
- **復旧時の切り戻しに60〜90秒かかります:** `delay up 60` のためです。そのあいだは次の段で通信が続きます。
- **AWSのTunnel3からTunnel4への切り替えで、返事が約14秒滞りました:** 失われたのは約1秒分だけですが、毎回起きるかは未確認です。
- **AWSとOCIの間の通信はR2の中でトンネルからトンネルへ転送されます:** R2で処理するので、応答時間は約200〜265msです。R2が止まると、AWSとOCIの間の通信も止まります。
- **OCIのサーバが固まることがあります:** 2026-11-24 に、TCPの接続まではできるのにSSHの応答が返らない状態（`Connection timed out during banner exchange`）になりました。ping には応答していました。SOFTRESET で再起動すると、STOPPING のまま約 7 分止まったあと（OS がシャットダウンに応答しないため）、強制的に再起動されて直りました。VM.Standard.E2.1.Micro はメモリが 1GB しかないので、メモリ不足の可能性があります。再び起きたら、再起動の前に OCI コンソールのシリアルコンソールで様子を確認してください。
- **R2はAWSから受け取った `10.20.0.0/16` をAWSに送り返しています:** `TO-AWS` が `10.20.0.0/16` を止めていないためです。AWS側でASのループとして捨てられるので実害はありませんが、整理するなら `TO-AWS` に `deny 10.20.0.0/16` を加えます。
- **R2のログの保存領域が4096バイトしかありません:** すぐにあふれるので、試験のときは `logging buffered 64000` で広げると便利です。
- **IAMユーザー `terraform-lab` の権限が、想定より広い可能性があります:** `vpn-lab-terraform` ポリシーは `t3.micro` / `t2.micro` しか許可していないはずなのに、`t3.small` の起動もDryRunで通りました。ほかにも広いポリシーが付いているか、確認してください。
