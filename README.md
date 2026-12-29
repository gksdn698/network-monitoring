# network-monitoring

1분마다 네트워크 품질을 측정해서 PostgreSQL에 쌓는 프로그램입니다.

## 구성

| 서비스 | 역할 |
| --- | --- |
| `collector` | 1분마다 측정하고 결과를 저장 (`collector/collector.py`) |
| `db` | 측정 결과를 보관하는 PostgreSQL 17 (`db/init.sql`) |
| `grafana` | 측정 결과를 그래프로 보여 주는 화면 (`grafana/`), 장애 알림 |

측정 대상은 `www.google.com`, `www.naver.com`, `8.8.8.8`입니다.

## 측정 항목

| 컬럼 | 뜻 |
| --- | --- |
| `ping_ms` | ping 5번의 평균 응답 시간 |
| `loss_pct` | ping 패킷 손실률(%) |
| `dns_ms` | 도메인 이름을 IP 주소로 바꾸는 시간 |
| `tcp_ms` | 서버 포트에 연결하는 시간 (웹은 443, 8.8.8.8은 53) |
| `http_ms` | 웹 페이지를 다 받을 때까지의 전체 시간 |
| `success` | DNS, TCP, 웹 응답이 모두 정상이면 `true` |
| `error` | 실패한 단계와 이유 |

8.8.8.8은 웹사이트가 아니라 DNS 서버의 IP 주소라서 `dns_ms`와 `http_ms`가 비어 있습니다.

**ping이 실패해도 장애로 보지 않습니다.** ping(ICMP)을 막아 둔 네트워크에서는 손실률이 100%여도
웹은 정상일 수 있기 때문입니다. ping 결과는 `loss_pct`에만 남기고 `success`에는 반영하지 않습니다.

## 실행

`.env` 파일에 비밀 값 세 개를 적은 뒤 실행합니다. `.env`는 GitHub에 올라가지 않습니다.

```
POSTGRES_PASSWORD=DB비밀번호
GRAFANA_PASSWORD=Grafana비밀번호
DISCORD_WEBHOOK_URL=디스코드웹훅주소
```


```bash
docker compose up -d --build
docker compose logs -f collector   # 측정 로그 보기 (Ctrl+C로 나가기)
```

## 대시보드

브라우저에서 http://localhost:3000/d/network-quality 를 열고 `admin`과 `GRAFANA_PASSWORD`로 로그인합니다.
Grafana 비밀번호는 처음 켤 때 한 번만 적용됩니다.

데이터 소스와 대시보드는 `grafana/` 폴더의 파일로 자동 등록되므로 화면에서 따로 설정하지 않아도 됩니다.
대시보드를 바꾸려면 `grafana/dashboards/network.json`을 고칩니다.

## 장애 알림

Grafana가 1분마다 검사해서 디스코드로 알립니다.

| 상황 | 알림 |
| --- | --- |
| 한 대상이 3번 연속 실패 | 🔴 접속 장애 |
| 최근 5번 중 2번 이상, 두 곳 이상이 함께 느림 | 🟡 인터넷 느려짐 |
| 장애가 끝나고 약 3분 동안 다시 끊기지 않거나, 최근 5번 중 함께 느린 측정이 1번 이하로 줄어듦 | 🟢 복구됨 |
| 한두 번만 실패하거나, ping만 실패하거나, 한 곳만 느림 | 보내지 않음 |

- 규칙: `grafana/provisioning/alerting/rules.yml`
- 보내는 곳: `grafana/provisioning/alerting/discord.yml` (이메일로 바꿀 때 고치는 파일)

**느려짐 기준**

- DNS 150ms, TCP 150ms, 웹 전체 1500ms 중 하나라도 넘으면 그 대상을 느리다고 봅니다. [평소 느린 편(p95)](analysis/README.md#2-평소-속도)의 약 3배입니다.
- 한 곳만 느리면 그 사이트의 문제일 수 있어서 알리지 않습니다. 느릴 때는 시간 초과로 실패하는 곳도 생기므로, 한 곳이 느리고 다른 곳이 실패한 것도 함께 느린 것으로 셉니다.
- 12월 28~29일의 실제 기록 471번에 이 규칙을 적용해 보니 [함께 느려진 5분](analysis/README.md#3-함께-느려진-5분-12월-28일-1214--1218)에서만 울렸습니다(12:16 감지, 12:22 복구).

**한계**

- 느려짐 기준은 약 하루의 기록으로 정했습니다. 다른 와이파이나 회선을 쓰면 평소 속도가 달라지므로 다시 정해야 합니다.
- 이 컴퓨터의 인터넷이 끊기면 디스코드로도 보낼 수 없습니다. 장애 알림은 인터넷이 돌아온 뒤에 늦게 도착합니다.
- 컴퓨터가 꺼지거나 측정 프로그램이 멈춘 것은 알리지 않습니다. 대시보드의 "현재 상태"에 "최근 5분 동안 측정 없음"으로 나옵니다.

## 저장된 값 확인

```bash
docker compose exec db psql -U monitor -d network -c "
SELECT to_char(measured_at AT TIME ZONE 'Asia/Seoul', 'HH24:MI:SS') AS time,
       target, ping_ms, loss_pct, dns_ms, tcp_ms, http_ms, success, error
FROM measurements ORDER BY id DESC LIMIT 9;"
```

## 기록 분석

실제로 쌓인 측정 기록을 SQL로 분석했습니다: [분석 보고서](analysis/README.md), [분석 SQL](analysis/analysis.sql)

## 백업과 복구

```bash
./scripts/backup.sh         # backups/ 폴더에 백업 파일 만들기
./scripts/restore-test.sh   # 가장 최근 백업이 정말 복구되는지 확인
```

- 측정을 켜 둔 채로 실행해도 됩니다.
- `restore-test.sh`는 시험용 DB(`network_restore_test`)를 따로 만들어 복구하고, 원본과 건수와 내용을 비교한 뒤 시험용 DB를 지웁니다. 원본 DB는 읽기만 합니다.
- `backups/`는 GitHub에 올라가지 않습니다.
- 노트북의 실제 기록으로 해 본 결과: [복구 연습 보고서](docs/incidents/2026-12-29-restore-drill.md)

**실제로 기록을 잃었을 때**

아래 명령은 지금 DB의 기록을 백업 시점으로 되돌립니다. **백업한 뒤에 쌓인 기록은 사라지므로** 정말 복구가 필요할 때만 씁니다.
`백업파일이름`은 `ls backups`로 확인한 이름으로 바꿉니다.

```bash
docker compose stop collector grafana
docker compose up -d db
docker compose exec -T db pg_restore -U monitor -d network --clean --if-exists --single-transaction < backups/백업파일이름.dump
docker compose up -d
```

`--single-transaction` 덕분에 복구가 도중에 실패하면 바뀐 것이 모두 취소되고 원래 상태로 남습니다.

**한계**

- 백업 파일이 같은 컴퓨터에 있어서 디스크가 고장 나면 함께 잃습니다. USB나 클라우드 같은 다른 곳에도 복사해 두어야 합니다.
- 백업은 직접 실행할 때만 만들어지고, 오래된 백업을 자동으로 지우지 않습니다.
- 측정 기록만 백업합니다. `.env`의 비밀번호와 Grafana 계정은 들어 있지 않습니다.
