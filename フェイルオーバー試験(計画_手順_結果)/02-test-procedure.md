# フェイルオーバー試験 実施内容

| 項目 | 内容 |
|---|---|
| 実施日時 | 2026-11-24 05:24〜05:36 UTC |
| 実施方法 | CML の MCP 経由で、R2 と desktop1 にコマンドを送って実施 |
| 関連文書 | [01-test-plan.md](01-test-plan.md)（計画）、[03-test-results.md](03-test-results.md)（結果） |

## 1. 事前確認（05:24〜05:25）
### 1.1 R2 の状態
```
show running-config | section ip sla 10|^track 10
show track 10
show running-config | include logging|service timestamps
show ip route 192.168.1.0 255.255.255.0 | include via
```
| 確認項目 | 結果 |
|---|---|
| track 10 | Up（ダウン判定の遅延 15 秒 / アップ判定の遅延 60 秒、10.10.1.10 への ping の応答 9ms） |
| track 20 | Up |
| Tunnel1〜4 | すべて up/up |
| BGP | 169.254.20.1 / .20.5 / .30.1 / .30.5 がすべて Established |
| 192.168.1.0/24 | R1 から BGP で受信（AD 20） |
| ログの時刻 | `service timestamps log datetime msec`（ミリ秒単位）。ログの保存領域は 4096 バイト |

### 1.2 AWS のサーバーの追加アドレス
```
R2# ping 10.20.1.11 source Ethernet0/1 repeat 3
!!!  Success rate is 100 percent (3/3), round-trip min/avg/max = 180/180/181 ms
```

### 1.3 ログの消去
`clear logging` を実行した。確認メッセージ `[confirm]` が出て、消去は行われなかった（次のコマンドを送ったときに確認メッセージが閉じた）。
そのため、ログには試験前のものも残っている。

## 2. 計測の開始（05:25:47）
desktop1 で、0.2 秒間隔の ping を裏で送り続け、応答に 1 行ずつ時刻を付けて記録した。
```sh
rm -f /tmp/fo.log
nohup sh -c 'ping -i 0.2 -W 1 192.168.1.10 | while read l; do echo "$(date +%H:%M:%S) $l"; done' > /tmp/fo.log 2>&1 &
```
開始を確認：`05:25:50 64 bytes from 192.168.1.10: seq=15 ttl=42 time=53.980 ms`（OCI に届いている）

## 3. 試験の実施
各手順では、R2 の設定モードで `do show clock` を実行して操作した時刻を記録し、そのあとインターフェースを操作した。
操作のあと、desktop1 の記録と R2 の経路を確認した。

### 手順 A：Tunnel1 を shutdown（05:26:12.982）
```
interface Tunnel1
 shutdown
```
| 確認（05:26:37〜05:26:53） | 結果 |
|---|---|
| desktop1 | `seq=248 time=55.652 ms`（届き続けている） |
| `show ip route 192.168.1.10` | `distance 5`、`via Tunnel2`（169.254.20.5） |
| track 10 | Up |

### 手順 B：Tunnel2 を shutdown（05:27:16.391）
```
interface Tunnel2
 shutdown
```
| 確認（05:27:55〜05:28:11） | 結果 |
|---|---|
| desktop1 | `seq=637 time=184.827 ms`（AWS に届いている） |
| `show ip route 192.168.1.10` | `distance 10`、`via Tunnel3`（169.254.30.1） |
| track 10 | Down |
| `show ip nat translations` | `icmp 172.17.2.1:54322 192.168.2.100:54322 192.168.1.10:54322 10.20.1.11:54322` |

### 手順 C：Tunnel3 を shutdown（05:28:34.627）
```
interface Tunnel3
 shutdown
```
| 確認（05:28:58〜） | 結果 |
|---|---|
| desktop1 | `seq=952 time=186.806 ms`（AWS に届き続けている） |
| `show ip route 192.168.1.10` | `distance 15`、`via Tunnel4`（169.254.30.5） |
| track 20 | Up |

### 手順 D：Tunnel4 を shutdown（05:29:36.870）
```
interface Tunnel4
 shutdown
```
| 確認（05:30:16〜05:30:31） | 結果 |
|---|---|
| desktop1 | `seq=1338 time=8.228 ms`（オンプレミスの ubuntu1 に届いている） |
| `show ip route 192.168.1.10` | `Known via "bgp 65002", distance 20`（R1 経由） |
| track 20 | Down |

### 手順 E：Tunnel3/4 を no shutdown（05:30:55.907）
```
interface Tunnel3
 no shutdown
interface Tunnel4
 no shutdown
```
| 確認（05:32:30〜05:33:12） | 結果 |
|---|---|
| desktop1 | `05:32:30 seq=2004 time=181.490 ms`（AWS に戻っている） |
| `show ip route 192.168.1.10` | `distance 10`、`via Tunnel3` |
| track 20 | Up（05:33:12 の時点で、最後の変化は 50 秒前） |

> desktop1 での待ち時間を `sleep 80` にしたところ、MCP のコマンドの制限時間（60 秒）を超えて失敗した。試験には影響しない。
> そのあとは、待ち時間を 55 秒未満にした。

### 手順 F：Tunnel1/2 を no shutdown（05:33:38.085）
```
interface Tunnel1
 no shutdown
interface Tunnel2
 no shutdown
```
| 確認（05:34:43〜05:35:58） | 結果 |
|---|---|
| desktop1 | `05:34:43 seq=2666 time=30.358 ms`（OCI に戻っている） |
| `show ip route 192.168.1.10` | `distance 1`、`via Tunnel1`（169.254.20.1） |
| track 10 | Up（05:35:58 の時点で、最後の変化は 1 分 16 秒前） |

## 4. 計測の終了と後片付け（05:36）
```sh
pkill -f "ping -i 0.2"
```
記録は 3168 行。R2 が試験前の状態に戻ったことを確認した。

| 確認項目 | 結果 |
|---|---|
| Tunnel1〜4 | すべて up/up |
| BGP | 4 セッションすべて Established |
| track 10 / track 20 | Up / Up |
| 192.168.1.10 | Tunnel1（OCI）経由 |

試験では、R2 の保存済み設定（startup-config）を変更していない。最後の状態は、実行中の設定と保存済みの設定で同じ（全トンネル no shutdown）。

## 5. 記録の分析に使ったコマンド（desktop1）
届かなかった seq 番号を、連続しているかたまりごとに数えた。
```sh
awk '/seq=/{split($0,a,"seq=");split(a[2],b," ");s=b[1]+0;seen[s]=1;if(!(s in t))t[s]=$1;if(s>m)m=s}
END{n=0;for(i=0;i<=m;i++)if(i in seen)n++;printf "sent~%d recv=%d lost=%d\n",m+1,n,m+1-n;
st=-1;for(i=0;i<=m+1;i++){if(!(i in seen)&&i<=m){if(st<0)st=i}else if(st>=0){
printf "MISS seq %d-%d (%d pkts=%.1fs) prev_ok=%s next_ok=%s\n",st,i-1,i-st,(i-st)*0.2,t[st-1],t[i];st=-1}}}' /tmp/fo.log
```
R2 では、次のコマンドで切り替えに関係するログを取り出した。
```
show logging | include LINEPROTO-5-UPDOWN: Line protocol on Interface Tunnel|TRACK|BGP-5-ADJCHANGE|IKEV2-5
```

## 6. 計画と違った点
| 内容 | 影響 |
|---|---|
| `clear logging` の確認メッセージで消去されず、ログの保存領域（4096 バイト）があふれて、手順 A のときのログが残らなかった | 手順 A の時刻は、操作した時刻と desktop1 の記録で判断した |
| 応答時間で行き先を見分ける方法では、OCI とオンプレミスの区別がつかなかった（範囲が重なる） | OCI とオンプレミスの区別は、R2 のルーティングテーブルで判断した |
| desktop1 での `sleep 80` が、MCP の制限時間（60 秒）で失敗した | 試験への影響はない。そのあとの待ち時間は 55 秒未満にした |
