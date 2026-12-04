# 【参考資料】AWS コンソールでの構築手順（Terraform を使わない場合）

| 項目 | 内容 |
|---|---|
| 版 | v1.02 |
| 作成日 | 2026-11-22 |
| 対象 | Multi-Cloud_VPN-Lab_aws |

## 変更履歴
| 日付 | 版 | 内容 |
|---|---|---|
| 2026-11-22 | v1.00 | terraformが利用できない場合における手動での参考構築手順として初版作成 |
| 2026-12-04 | v1.01 | 変更履歴等の追記・記載。0. 始める前において、記述内容に誤りがあったので記載を修正。EC2にてPublic IP利用時のコストに関する記述を追記|
| 2026-12-04 | v1.02 | EC2にてPublic IPの要否、利用時のコストに関する記述を追記|

`terraform/` のコードと同じ構成を、マネジメントコンソールで手で作る手順です。Terraform が使える環境であれば以下参照は不要です。
値はすべて Terraform の初期値（`variables.tf`）に合わせています。

- Terraform が使えない場合、やむをえずCMLとの接続環境を手動で作るための参考手順です。2026年11月時点の記載のため、その都度最新の手順を確認してください。
- 手で作ったリソースは Terraform の state に入りません。あとで Terraform に戻す場合は、手で作ったものを先に削除するか、`terraform import` で取り込んでください。
- コンソールの表示名は、時期によって少し変わることがあります。

## 0. 始める前に

| 確認すること | 内容 |
|---|---|
| リージョン | 右上で リージョンを選ぶ(本LABと同様にシドニーであれば**アジアパシフィック（シドニー）ap-southeast-2** を選ぶ)。本手順では以後、シドニーを前提として記載。 |
| 自宅のグローバルIP | 現在の値を確認する（本書では例として `203.0.113.10` と表記しているので、自分のグローバルIPに読み替える） |
| SSH 公開鍵 | `~/.ssh/id_ed25519.pub`（EC2 のキーペアとしてインポートする） |
| 料金 | Site-to-Site VPN は無料枠の対象外（1時間あたり約0.05ドル）。使わないときは「13. 片付け」を参照 |

**タグ（任意）:** Terraform では、すべてのリソースに `Project = Hybrid_Multi-Cloud_VPN-Lab`、`ManagedBy = terraform` を付けています。手で作る場合は、`ManagedBy = console` にしておくと区別しやすくなります。

## 作るものと順番

| # | リソース | 名前（Name タグ） | 主な値 |
|---|---|---|---|
| 1 | VPC | `homelab-vpc` | `10.20.0.0/16`、DNS 解決・DNS ホスト名 有効 |
| 2 | サブネット | `homelab-subnet-server` | `10.20.1.0/24`、`ap-southeast-2a`、パブリックIP自動割り当て 有効 |
| 3 | インターネットゲートウェイ | `homelab-igw` | VPC にアタッチ |
| 4 | ルートテーブル | `homelab-rt-server` | `0.0.0.0/0` → IGW、サブネットに関連付け |
| 5 | セキュリティグループ | `homelab-sg-server` | インバウンド5件、アウトバウンド全許可 |
| 6 | 仮想プライベートゲートウェイ | `homelab-vgw` | ASN `64512`、VPC にアタッチ |
| 7 | ルート伝播 | — | `homelab-rt-server` で VGW の伝播を有効化 |
| 8 | カスタマーゲートウェイ | `homelab-cgw-r2` | ASN `65002`、IP `203.0.113.10` |
| 9 | Site-to-Site VPN 接続 | `homelab-vpn-home` | BGP、トンネル内側 `169.254.30.0/30` と `169.254.30.4/30`、暗号の設定 |
| 10 | キーペア | `homelab-key` | `id_ed25519.pub` をインポート |
| 11 | EC2 インスタンス | `homelab-aws-server` | Amazon Linux 2023、`t3.micro`、`10.20.1.10` と `10.20.1.11` |
| 12 | R2 の設定 | — | Tunnel3/4、BGP、移行用 NAT |

---

## 1. VPC

1. 検索欄に `VPC` と入力し、**VPC** を開く
2. 左メニュー **お使いの VPC** → **VPC を作成**
3. 次のとおり入力する
   - 作成するリソース：**VPC のみ**
   - 名前タグ：`homelab-vpc`
   - IPv4 CIDR ブロック：**IPv4 CIDR の手動入力**、`10.20.0.0/16`
   - IPv6 CIDR ブロック：**IPv6 CIDR ブロックなし**
   - テナンシー：**デフォルト**
4. **VPC を作成**
5. 作成した VPC の画面で **アクション** → **VPC の設定を編集**
   - **DNS 解決を有効化**：チェック
   - **DNS ホスト名を有効化**：チェック
   - **保存**

## 2. サブネット

1. 左メニュー **サブネット** → **サブネットを作成**
2. 次のとおり入力する
   - VPC ID：`homelab-vpc`
   - サブネット名：`homelab-subnet-server`
   - アベイラビリティーゾーン：`アジアパシフィック (シドニー) / ap-southeast-2a`
   - IPv4 サブネット CIDR ブロック：`10.20.1.0/24`
3. **サブネットを作成**
4. 作成したサブネットを選び、**アクション** → **サブネットの設定を編集**
   - **パブリック IPv4 アドレスの自動割り当てを有効化**：チェック　→1時間あたり約0.005ドルかかるので、筆者のように検証目的で利用する場合はチェックが必要ですが、そうでない場合はチェック不要です
   - **保存**

## 3. インターネットゲートウェイ

1. 左メニュー **インターネットゲートウェイ** → **インターネットゲートウェイの作成**
2. 名前タグ：`homelab-igw` → **インターネットゲートウェイの作成**
3. 画面上部の **VPC へアタッチ**（または **アクション** → **VPC にアタッチ**）
4. `homelab-vpc` を選び → **インターネットゲートウェイのアタッチ**

## 4. ルートテーブル

1. 左メニュー **ルートテーブル** → **ルートテーブルを作成**
2. 名前：`homelab-rt-server`、VPC：`homelab-vpc` → **ルートテーブルを作成**
3. **ルート** タブ → **ルートを編集** → **ルートを追加**
   - 送信先：`0.0.0.0/0`
   - ターゲット：**インターネットゲートウェイ** → `homelab-igw`
   - **変更を保存**
4. **サブネットの関連付け** タブ → 「明示的なサブネットの関連付け」の **サブネットの関連付けを編集**
   - `homelab-subnet-server` にチェック → **関連付けを保存**

CML と OCI への経路はここに書きません。VPN の BGP で自動で入ります（手順7）。

## 5. セキュリティグループ

1. 左メニュー **セキュリティグループ** → **セキュリティグループを作成**
2. 基本的な詳細
   - セキュリティグループ名：`homelab-sg-server`
   - 説明：`Test server: all from VPN side, SSH from home`
   - VPC：`homelab-vpc`
3. **インバウンドルール** → **ルールを追加** を5回押して、次のとおり入力する

| タイプ | プロトコル / ポート | ソース | 説明 |
|---|---|---|---|
| すべてのトラフィック | すべて | カスタム `192.168.0.0/16` | `All from VPN side` |
| すべてのトラフィック | すべて | カスタム `10.10.0.0/16` | `All from VPN side` |
| すべてのトラフィック | すべて | カスタム `172.17.2.0/24` | `All from VPN side` |
| SSH | TCP 22 | カスタム `203.0.113.10/32` | `Management SSH from home public IP` |
| カスタム ICMP - IPv4 | 宛先到達不能（タイプ3）/ フラグメント化が必要（コード4） | カスタム `0.0.0.0/0` | `Path MTU discovery` |

- `192.168.0.0/16` は CML 側、`10.10.0.0/16` は OCI、`172.17.2.0/24` は R2 が NAT した後の desktop1 の LAN です。
- `172.17.2.0/24` は移行用 NAT（`migration_nat_enabled = true`）のためのルールです。NAT を使わない場合は不要です。
4. **アウトバウンドルール**：最初からある「すべてのトラフィック / `0.0.0.0/0`」をそのまま残す
5. **セキュリティグループを作成**

## 6. 仮想プライベートゲートウェイ（VGW）

1. 左メニュー **仮想プライベートネットワーク (VPN)** → **仮想プライベートゲートウェイ** → **仮想プライベートゲートウェイを作成**
2. 次のとおり入力する
   - 名前タグ：`homelab-vgw`
   - 自律システム番号 (ASN)：**カスタム ASN**、`64512`
3. **仮想プライベートゲートウェイを作成**
4. 作成した VGW を選び、**アクション** → **VPC へアタッチ** → `homelab-vpc` → **VPC へアタッチ**
5. 状態が **attached** になるまで待つ（1〜2分）

## 7. ルート伝播

1. 左メニュー **ルートテーブル** → `homelab-rt-server`
2. **ルート伝播** タブ → **ルート伝播の編集**
3. `homelab-vgw` の **伝播** を **有効化** にチェック → **保存**

## 8. カスタマーゲートウェイ（R2）

1. 左メニュー **カスタマーゲートウェイ** → **カスタマーゲートウェイを作成**
2. 次のとおり入力する
   - 名前タグ：`homelab-cgw-r2`
   - BGP ASN：`65002`
   - IP アドレス：`203.0.113.10`
   - 証明書 ARN：空欄
   - デバイス：空欄（任意で `R2`）
3. **カスタマーゲートウェイを作成**

R2 は NAT の内側にいますが、ここには外側のグローバルIP（`203.0.113.10`）を入れます。R2 はこのアドレスを IKE ID として名乗ります。

## 9. Site-to-Site VPN 接続

### 9-1. 基本の設定
1. 左メニュー **Site-to-Site VPN 接続** → **VPN 接続を作成する**
2. 次のとおり入力する
   - 名前タグ：`homelab-vpn-home`
   - ターゲットゲートウェイのタイプ：**仮想プライベートゲートウェイ** → `homelab-vgw`
   - カスタマーゲートウェイ：**既存** → `homelab-cgw-r2`
   - ルーティングオプション：**動的 (BGP が必要)**
   - トンネル内部の IP バージョン：**IPv4**
   - ローカル IPv4 ネットワーク CIDR / リモート IPv4 ネットワーク CIDR：空欄（`0.0.0.0/0` のまま）
   - 外部 IP アドレスタイプ：**PublicIpv4**
   - 高速化：無効のまま

### 9-2. トンネル1・トンネル2の設定
**トンネルオプション** で、トンネルごとに次を設定します。

| 項目 | トンネル1 | トンネル2 |
|---|---|---|
| トンネル内部 IPv4 CIDR | `169.254.30.0/30` | `169.254.30.4/30` |
| 事前共有キー | 空欄（AWS が生成） | 空欄（AWS が生成） |

**トンネル1の詳細オプションを編集**（トンネル2も同じ内容で **トンネル2の詳細オプションを編集**）を開き、次のとおりにします。複数選べる項目は、表の値**だけ**を残し、ほかのチェックを外します。

| 項目 | 値 |
|---|---|
| フェーズ 1 暗号化アルゴリズム | `AES256` だけ |
| フェーズ 2 暗号化アルゴリズム | `AES256-GCM-16` だけ |
| フェーズ 1 整合性アルゴリズム | `SHA2-384` だけ |
| フェーズ 2 整合性アルゴリズム | 初期値のまま（GCM なので使われません） |
| フェーズ 1 DH グループ番号 | `20` だけ |
| フェーズ 2 DH グループ番号 | `20` だけ |
| IKE バージョン | `ikev2` だけ |
| フェーズ 1 ライフタイム（秒） | `28800` |
| フェーズ 2 ライフタイム（秒） | `3600` |
| DPD タイムアウト（秒） | `30` |
| DPD タイムアウトアクション | **クリア** |
| スタートアップアクション | **追加**（R2 は NAT の内側なので、AWS は待つだけにして R2 から接続を始める） |
| そのほか（キー再生成の時間など） | 初期値のまま |

3. **VPN 接続を作成する**
4. 状態が **使用可能** になるまで待つ（5〜10分）。この時点から料金がかかります

### 9-3. R2 の設定に使う値を控える
1. `homelab-vpn-home` を選び、**トンネルの詳細** タブを見る
   - トンネル内部 CIDR が `169.254.30.0/30` の行の **外部 IP アドレス** → **トンネル1のエンドポイント**
   - トンネル内部 CIDR が `169.254.30.4/30` の行の **外部 IP アドレス** → **トンネル2のエンドポイント**
   - 状態は、R2 を設定するまで **Down** のままです
2. 画面右上の **設定をダウンロードする**
   - ベンダー：**Generic**、IKE バージョン：**ikev2** → **ダウンロード**
   - ファイルの中の `Pre-Shared Key` が、トンネルごとの事前共有キーです（IPSec Tunnel #1 がトンネル1）
   - **このファイルは鍵を含むので、Git のフォルダには置かず、使い終わったら削除してください**

| 控える値 | 手順12で置き換える文字 |
|---|---|
| トンネル1のエンドポイント | `<T1_IP>` |
| トンネル2のエンドポイント | `<T2_IP>` |
| トンネル1の事前共有キー | `<T1_PSK>` |
| トンネル2の事前共有キー | `<T2_PSK>` |

トンネルの内側のアドレスは、ここで指定したので決まっています（AWS 側 `169.254.30.1` / `.5`、R2 側 `.2` / `.6`）。

## 10. キーペア

1. 検索欄に `EC2` と入力し、**EC2** を開く
2. 左メニュー **ネットワーク & セキュリティ** → **キーペア** → **アクション** → **キーペアをインポート**
3. 名前：`homelab-key`
4. **ファイルを参照** で `id_ed25519.pub` を選ぶか、中身（`ssh-ed25519 AAAA...`）を貼る
5. **キーペアをインポート**

## 11. EC2 インスタンス

1. 左メニュー **インスタンス** → **インスタンスを起動**
2. 名前：`homelab-aws-server`
3. アプリケーションおよび OS イメージ
   - **Amazon Linux** → **Amazon Linux 2023 kernel-6.x AMI**（「無料利用枠の対象」と表示されているもの）
   - アーキテクチャ：**64 ビット (x86)**
4. インスタンスタイプ：`t3.micro`（「無料利用枠の対象」と表示されていること。なければ `t2.micro`）
5. キーペア：`homelab-key`
6. ネットワーク設定 → **編集**
   - VPC：`homelab-vpc`
   - サブネット：`homelab-subnet-server`
   - パブリック IP の自動割り当て：**有効化**
   - ファイアウォール：**既存のセキュリティグループを選択する** → `homelab-sg-server`
   - **高度なネットワーク設定** を開く
     - プライマリ IP：`10.20.1.10`
     - セカンダリ IP：**手動で割り当てる** → **IP を追加** → `10.20.1.11`
7. ストレージ：初期値（8 GiB gp3）のまま。無料枠は 30 GiB まで
8. **高度な詳細** を開く
   - クレジット仕様：**スタンダード**（CPU クレジットの超過課金を防ぐ。Terraform の `cpu_credits = "standard"` と同じ）
   - メタデータのバージョン：**V2 のみ (トークンは必須)**
9. 右側の概要でインスタンスタイプなどを確認し、**インスタンスを起動**

- `10.20.1.10` は監視と直接アクセス用、`10.20.1.11` は R2 が `192.168.1.10` から変換する宛先です。
- パブリック IPv4 アドレスは、無料枠を超えると1時間ごとに課金されます。

## 12. R2 の設定

`terraform output -raw r2_aws_config` が出すものと同じ内容です。`<T1_IP>`、`<T2_IP>`、`<T1_PSK>`、`<T2_PSK>` を手順9-3で控えた値に置き換えて、R2 の `configure terminal` に貼ってください。

```
! ----- WAN interface on the new external connector -----
interface Ethernet0/3
 description WAN to AWS (ext-conn, bridge)
 no ip dhcp client request router
 ip address dhcp
 no shutdown
!
ip route <T1_IP> 255.255.255.255 Ethernet0/3 192.168.220.2
ip route <T2_IP> 255.255.255.255 Ethernet0/3 192.168.220.2
!
! ----- IKEv2 / IPsec -----
crypto ikev2 proposal AWS-PROP
 encryption aes-cbc-256
 integrity sha384
 group 20
!
crypto ikev2 policy AWS-POL
 proposal AWS-PROP
!
crypto ikev2 keyring AWS-KR
 peer AWS-T1
  address <T1_IP>
  pre-shared-key <T1_PSK>
 peer AWS-T2
  address <T2_IP>
  pre-shared-key <T2_PSK>
!
crypto ikev2 profile AWS-PROF
 match identity remote address <T1_IP> 255.255.255.255
 match identity remote address <T2_IP> 255.255.255.255
 identity local address 203.0.113.10
 authentication remote pre-share
 authentication local pre-share
 keyring local AWS-KR
 lifetime 28800
 dpd 10 3 periodic
!
crypto ipsec transform-set AWS-TS esp-gcm 256
 mode tunnel
!
crypto ipsec profile AWS-IPSEC
 set transform-set AWS-TS
 set pfs group20
 set security-association lifetime seconds 3600
 set ikev2-profile AWS-PROF
!
interface Tunnel3
 description AWS tunnel 1
 ip address 169.254.30.2 255.255.255.252
 ip mtu 1400
 ip tcp adjust-mss 1360
 tunnel source Ethernet0/3
 tunnel mode ipsec ipv4
 tunnel destination <T1_IP>
 tunnel protection ipsec profile AWS-IPSEC
!
interface Tunnel4
 description AWS tunnel 2
 ip address 169.254.30.6 255.255.255.252
 ip mtu 1400
 ip tcp adjust-mss 1360
 tunnel source Ethernet0/3
 tunnel mode ipsec ipv4
 tunnel destination <T2_IP>
 tunnel protection ipsec profile AWS-IPSEC
!
! ----- BGP -----
ip prefix-list TO-AWS seq 5 deny 172.16.2.0/24
ip prefix-list TO-AWS seq 1000 permit 0.0.0.0/0 le 32
!
router bgp 65002
 neighbor 169.254.30.1 remote-as 64512
 neighbor 169.254.30.1 description AWS
 neighbor 169.254.30.1 timers 10 30 30
 neighbor 169.254.30.5 remote-as 64512
 neighbor 169.254.30.5 description AWS
 neighbor 169.254.30.5 timers 10 30 30
 address-family ipv4
  neighbor 169.254.30.1 activate
  neighbor 169.254.30.1 prefix-list TO-AWS out
  neighbor 169.254.30.5 activate
  neighbor 169.254.30.5 prefix-list TO-AWS out
 exit-address-family
!
! ===== Migration: 192.168.1.10 = OCI (1st) -> AWS (2nd) -> on-prem ubuntu1 (3rd) =====
interface Ethernet0/1
 ip nat inside
!
interface Tunnel3
 ip nat outside
!
interface Tunnel4
 ip nat outside
!
ip nat inside source static network 192.168.2.0 172.17.2.0 /24
ip nat outside source static 10.20.1.11 192.168.1.10
!
ip sla 20
 icmp-echo 10.20.1.10 source-interface Ethernet0/1
 threshold 1000
 timeout 1000
 frequency 5
ip sla schedule 20 life forever start-time now
!
track 20 ip sla 20 reachability
 delay down 15 up 60
!
ip route 192.168.1.10 255.255.255.255 Tunnel3 169.254.30.1 10 track 20
ip route 192.168.1.10 255.255.255.255 Tunnel4 169.254.30.5 15 track 20
!
ip route 172.17.2.0 255.255.255.0 Null0
!
ip prefix-list TO-OCI seq 5 deny 172.17.2.0/24
ip prefix-list TO-OCI seq 1000 permit 0.0.0.0/0 le 32
ip prefix-list TO-R1 seq 20 deny 172.17.2.0/24
!
router bgp 65002
 address-family ipv4
  network 172.17.2.0 mask 255.255.255.0
  neighbor 169.254.20.1 prefix-list TO-OCI out
  neighbor 169.254.20.5 prefix-list TO-OCI out
 exit-address-family
!
end
```

貼り終わったら、特権モードで BGP のフィルタを反映し、`write memory` で保存します。

```
clear ip bgp * soft
write memory
```

- 移行用 NAT を使わない場合は、`! ===== Migration` 以降（`end` の手前まで）を貼らないでください。
- 前提として、CML で R2 の e0/3 を新しい ext-conn（ブリッジ）につないでおく必要があります（`network-segments.md` を参照）。

## 13. 動作確認

**AWS コンソール**
| 確認すること | 場所 | 期待する結果 |
|---|---|---|
| トンネル | VPC → Site-to-Site VPN 接続 → `homelab-vpn-home` → **トンネルの詳細** | 2本とも **Up**（詳細に「2 BGP ROUTES」など） |
| 伝播した経路 | VPC → ルートテーブル → `homelab-rt-server` → **ルート** | `192.168.1.0/24`、`192.168.2.0/24`、`10.10.1.0/24`、`172.17.2.0/24` などが「伝播済み：はい」で入っている |
| サーバー | EC2 → インスタンス → `homelab-aws-server` | 状態「実行中」、ステータスチェック「2/2 のチェックに合格」 |

**R2**
```
show crypto ikev2 sa
show crypto ipsec sa | include Tunnel|pkts
show ip bgp summary
show track 20
show ip route 192.168.1.10
show ip nat translations
show ip bgp neighbors 169.254.20.1 advertised-routes
ping 10.20.1.10 source Ethernet0/1
```
- `show ip bgp neighbors 169.254.20.1 advertised-routes` に `172.17.2.0/24` が**出ない**こと（OCI に渡していない）
- OCI のサーバーが動いている間は、`192.168.1.10` は Tunnel1（OCI）経由のままです。AWS の段を試すときは、OCI のサーバーを止めてください。

**desktop1**
- `ping 10.20.1.10`（AWS のサーバーへ直接）
- OCI のサーバーを止めた状態で `ping 192.168.1.10`（NAT 経由で AWS のサーバーに届く）

## 14. 片付け（料金を止める）

**VPN だけ止める（料金の大半）**
1. VPC → **Site-to-Site VPN 接続** → `homelab-vpn-home` → **アクション** → **VPN 接続を削除**

作り直すと、トンネルのエンドポイントと事前共有キーが変わります。そのため、手順9からやり直し、R2 の `crypto ikev2 keyring AWS-KR`、`match identity`、`tunnel destination`、e0/3 への `/32` ルートを新しい値に直してください。

**すべて削除する（この順番で）**
1. EC2 → インスタンス → `homelab-aws-server` → **インスタンスの状態** → **インスタンスを終了**
2. VPC → Site-to-Site VPN 接続 → `homelab-vpn-home` を削除
3. カスタマーゲートウェイ → `homelab-cgw-r2` を削除
4. 仮想プライベートゲートウェイ → `homelab-vgw` → **VPC からデタッチ** → デタッチされたら削除
5. お使いの VPC → `homelab-vpc` → **アクション** → **VPC を削除**（サブネット、IGW、ルートテーブル、セキュリティグループもまとめて削除される）
6. EC2 → キーペア → `homelab-key` を削除（任意）

R2 の Tunnel3/4、IP SLA 20、track 20、NAT の設定は残るので、不要なら `no` で外してください。
