# フェイルオーバー試験 計画書

| 項目 | 内容 |
|---|---|
| 試験名 | 移行先サーバー（192.168.1.10）のフェイルオーバー試験 |
| 実施日 | 2026-11-24 |
| 対象ラボ | Hybrid_Multi-Cloud_VPN-Lab（CML） |
| 関連文書 | [02-test-procedure.md](02-test-procedure.md)（実施内容）、[03-test-results.md](03-test-results.md)（結果） |

> この計画書は、試験を実施したときの方針と判定基準を文書にまとめたものです。

## 1. 目的
desktop1 から見た 192.168.1.10（移行先サーバーの代表アドレス）が、トンネルの障害と復旧に合わせて、
次の優先順位どおりに切り替わることを確認する。あわせて、それぞれの切り替えにかかる時間を記録する。

**OCI（1 番目）→ AWS（2 番目）→ オンプレミスの ubuntu1（3 番目）**

## 2. 範囲
| 対象 | 対象外 |
|---|---|
| R2 のトンネル（Tunnel1〜4）が落ちたときの切り替え | サーバーだけが応答しない障害（トンネルは生きている状態） |
| トンネルが復旧したときの切り戻し | AWS や OCI 側の設備の障害 |
| AWS 経由になったときの R2 の NAT | 性能（帯域、大量の通信） |
| 切り替え時間と、そのとき失われる ping の数 | R1 側の障害 |

## 3. 試験環境
### 3.1 構成
```
desktop1 (192.168.2.100) ── R2 ──┬─ Tunnel1/2 (Ethernet0/2) ── OCI 東京 ap-tokyo-1
                                 │     DRG の NAT：宛先 192.168.1.10 → 10.10.1.10
                                 ├─ Tunnel3/4 (Ethernet0/3) ── AWS シドニー ap-southeast-2
                                 │     R2 の NAT：宛先 192.168.1.10 → 10.20.1.11
                                 └─ Ethernet0/0 ── R1 ── ubuntu1 (192.168.1.10、実機)
```

### 3.2 主な構成要素
| 構成要素 | 内容 |
|---|---|
| R2 | IOL-XE 17.18.2、AS 65002 |
| OCI のトンネル | Tunnel1：`<OCI_TUNNEL1_IP>`（内側 169.254.20.1/.2）、Tunnel2：`<OCI_TUNNEL2_IP>`（内側 169.254.20.5/.6）、Oracle の AS 31898 |
| AWS のトンネル | Tunnel3：`<AWS_TUNNEL1_IP>`（内側 169.254.30.1/.2）、Tunnel4：`<AWS_TUNNEL2_IP>`（内側 169.254.30.5/.6）、AWS の AS 64512 |
| OCI のサーバー | 10.10.1.10 |
| AWS のサーバー | EC2（t3.micro）、主アドレス 10.20.1.10、追加アドレス 10.20.1.11 |
| オンプレミス | ubuntu1 192.168.1.10（R1 の配下） |

### 3.3 切り替えの仕組み（R2）
| 順位 | 192.168.1.10/32 宛ての経路 | AD | 監視 |
|---|---|---|---|
| 1 | Tunnel1（OCI） | 1 | track 10 |
| 2 | Tunnel2（OCI） | 5 | track 10 |
| 3 | Tunnel3（AWS） | 10 | track 20 |
| 4 | Tunnel4（AWS） | 15 | track 20 |
| 5 | 192.168.1.0/24 を R1 経由（BGP） | 20 | ― |

- track 10：IP SLA 10 で、Ethernet0/1 から 10.10.1.10 に ping する
- track 20：IP SLA 20 で、Ethernet0/1 から 10.20.1.10 に ping する
- IP SLA の設定（両方共通）：間隔 5 秒、タイムアウト 1 秒、しきい値 1000 ms
- track の設定（両方共通）：ダウン判定の遅延 15 秒、アップ判定の遅延 60 秒

## 4. 試験の前提
- Tunnel1〜4 がすべて up/up で、BGP の 4 セッションがすべて Established であること
- track 10 と track 20 がどちらも Up であること
- desktop1 から 192.168.1.10 に届き、行き先が OCI であること
- AWS のサーバーの追加アドレス 10.20.1.11 が応答すること
- 試験中は、OCI への通信が一時的に止まることを了承していること

## 5. 障害の起こし方
R2 で該当するトンネルを `shutdown` し、トンネルの障害を起こす。復旧は `no shutdown` で行う。

## 6. 計測方法
| 計測項目 | 方法 |
|---|---|
| 届かなかった ping | desktop1 から 192.168.1.10 に 0.2 秒間隔で ping を送り続け、応答に 1 行ずつ時刻を付けて `/tmp/fo.log` に記録する。応答のなかった seq 番号を数える（1 個 = 0.2 秒分） |
| 行き先 | 応答時間で見分ける（AWS 約 180ms、OCI 10〜100ms、オンプレミス約 5〜12ms）。あわせて R2 の `show ip route 192.168.1.10` で確認する |
| 切り替えの時刻 | R2 のログ（ミリ秒単位）の `%LINEPROTO-5-UPDOWN`、`%BGP-5-ADJCHANGE`、`%TRACK-6-STATE` を、操作した時刻（`show clock`）と照らし合わせる |
| AWS 経由の NAT | R2 の `show ip nat translations` |

## 7. 試験項目と期待結果
| 番号 | 操作 | 期待する切り替え | 期待結果 |
|---|---|---|---|
| A | Tunnel1 を shutdown | OCI Tunnel1 → OCI Tunnel2 | 経路が Tunnel2（AD 5）になり、OCI に届き続ける |
| B | Tunnel2 も shutdown | OCI → AWS Tunnel3 | 経路が Tunnel3（AD 10）になり、宛先が 10.20.1.11 に NAT されて AWS に届く |
| C | Tunnel3 も shutdown | AWS Tunnel3 → AWS Tunnel4 | 経路が Tunnel4（AD 15）になり、AWS に届き続ける |
| D | Tunnel4 も shutdown | AWS → オンプレミスの ubuntu1 | スタティックルートがなくなり、R1 経由の BGP ルートで ubuntu1 に届く |
| E | Tunnel3/4 を no shutdown | オンプレミス → AWS | track 20 が Up になったあと、Tunnel3 で AWS に戻る |
| F | Tunnel1/2 を no shutdown | AWS → OCI | track 10 が Up になったあと、Tunnel1 で OCI に戻る |

## 8. 合否の基準
| 区分 | 基準 |
|---|---|
| 切り替え（A〜D） | 期待する行き先に切り替わり、届かない時間が **5 秒以内** |
| 切り戻し（E、F） | 期待する行き先に戻り、戻るまでの間も次の順位の行き先で通信が続く（届かない ping がない） |
| 共通 | 試験のあと、全トンネル・BGP・track が試験前の状態に戻る |

## 9. 元に戻す手順
試験の途中で止める場合も含め、最後に必ず次を実行する。
```
interface Tunnel1
 no shutdown
interface Tunnel2
 no shutdown
interface Tunnel3
 no shutdown
interface Tunnel4
 no shutdown
```
戻したあと、`show ip interface brief | include Tunnel`、`show ip bgp summary`、`show track` で、試験前の状態に戻ったことを確認する。

## 10. リスク
| リスク | 対策 |
|---|---|
| 試験中、OCI への通信が止まる | ラボ専用の環境なので許容する |
| R2 の設定を元に戻し忘れる | 9 章の手順で必ず戻す。試験では R2 の保存済み設定（`write memory`）を変更しない |
| AWS の VPN 接続の料金 | 試験時間は短いので許容する（1 時間あたり約 $0.05） |
