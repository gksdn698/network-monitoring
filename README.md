# network-monitoring

1분마다 네트워크 품질을 측정해서 PostgreSQL에 쌓는 프로그램입니다.

## 구성

| 서비스 | 역할 |
| --- | --- |
| `collector` | 1분마다 측정하고 결과를 저장 (`collector/collector.py`) |
| `db` | 측정 결과를 보관하는 PostgreSQL 17 (`db/init.sql`) |
| `grafana` | 측정 결과를 그래프로 보여 주는 화면 (`grafana/`) |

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

`.env` 파일에 비밀번호 두 개를 적은 뒤 실행합니다. `.env`는 GitHub에 올라가지 않습니다.

```
POSTGRES_PASSWORD=DB비밀번호
GRAFANA_PASSWORD=Grafana비밀번호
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

## 저장된 값 확인

```bash
docker compose exec db psql -U monitor -d network -c "
SELECT to_char(measured_at AT TIME ZONE 'Asia/Seoul', 'HH24:MI:SS') AS time,
       target, ping_ms, loss_pct, dns_ms, tcp_ms, http_ms, success, error
FROM measurements ORDER BY id DESC LIMIT 9;"
```
