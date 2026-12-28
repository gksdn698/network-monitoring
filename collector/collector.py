"""1분마다 네트워크 상태를 재서 PostgreSQL에 저장하는 프로그램"""
import http.client
import re
import socket
import subprocess
import time
import urllib.request

import psycopg

# 측정 대상. url이 None이면 웹 응답은 재지 않는다.
# 8.8.8.8은 웹사이트가 아니라 구글 DNS 서버라서 DNS용 53번 포트로 연결해 본다.
TARGETS = [
    {"host": "www.google.com", "port": 443, "url": "https://www.google.com"},
    {"host": "www.naver.com", "port": 443, "url": "https://www.naver.com"},
    {"host": "8.8.8.8", "port": 53, "url": None},
]
INTERVAL = 60  # 측정 주기(초)
TIMEOUT = 3    # 응답을 기다리는 최대 시간(초)


def elapsed_ms(start):
    """start부터 지금까지 걸린 시간을 밀리초로 돌려준다."""
    return (time.perf_counter() - start) * 1000


def measure_dns(host):
    """도메인 이름을 IP 주소로 바꾸는 데 걸린 시간"""
    start = time.perf_counter()
    ip = socket.gethostbyname(host)
    return ip, elapsed_ms(start)


def measure_ping(ip):
    """ping을 5번 보내 평균 응답 시간과 손실률을 구한다."""
    output = subprocess.run(
        ["ping", "-n", "-c", "5", "-W", str(TIMEOUT), ip],
        capture_output=True, text=True,
    ).stdout
    loss = re.search(r"([\d.]+)% packet loss", output)
    average = re.search(r"= [\d.]+/([\d.]+)/", output)  # 최소/평균/최대 중 평균
    return (
        float(average.group(1)) if average else None,
        float(loss.group(1)) if loss else None,
    )


def measure_tcp(ip, port):
    """서버의 포트에 TCP로 연결하는 데 걸린 시간"""
    start = time.perf_counter()
    with socket.create_connection((ip, port), timeout=TIMEOUT):
        return elapsed_ms(start)


def measure_http(url):
    """웹 페이지를 요청해서 다 받을 때까지 걸린 시간(DNS, TCP 시간 포함)"""
    request = urllib.request.Request(url, headers={"User-Agent": "network-monitoring"})
    start = time.perf_counter()
    with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
        response.read()
    return elapsed_ms(start)


def measure(target):
    """대상 하나를 측정한다. 중간에 실패하면 남은 항목은 빈 값(None)으로 둔다."""
    result = {
        "target": target["host"],
        "ping_ms": None, "loss_pct": None, "dns_ms": None,
        "tcp_ms": None, "http_ms": None,
        "success": False, "error": None,
    }
    step = "DNS"
    try:
        ip, dns_ms = measure_dns(target["host"])
        if ip != target["host"]:  # 대상이 IP 주소면 DNS 조회가 없으므로 비워 둔다
            result["dns_ms"] = dns_ms

        # ping을 막아 둔 네트워크도 있어서 ping 실패는 장애로 보지 않고 손실률만 남긴다.
        step = "PING"
        result["ping_ms"], result["loss_pct"] = measure_ping(ip)

        step = "TCP"
        result["tcp_ms"] = measure_tcp(ip, target["port"])

        if target["url"]:
            step = "HTTP"
            result["http_ms"] = measure_http(target["url"])

        result["success"] = True
    # 연결 거부, 시간 초과, 이름 조회 실패는 OSError, 잘못된 웹 응답은 HTTPException이다
    except (OSError, http.client.HTTPException) as error:
        result["error"] = f"{step}: {error}"
    return result


def save(results):
    """측정 결과를 저장한다. 접속 정보는 compose.yaml의 PG... 환경 변수에서 읽는다."""
    with psycopg.connect(connect_timeout=5) as connection:
        for result in results:
            connection.execute(
                """
                INSERT INTO measurements
                    (target, ping_ms, loss_pct, dns_ms, tcp_ms, http_ms, success, error)
                VALUES
                    (%(target)s, %(ping_ms)s, %(loss_pct)s, %(dns_ms)s,
                     %(tcp_ms)s, %(http_ms)s, %(success)s, %(error)s)
                """,
                result,
            )


def main():
    print("측정을 시작합니다.")
    while True:
        results = [measure(target) for target in TARGETS]
        for result in results:
            print(result)
        try:
            save(results)
            print(f"{len(results)}건 저장 완료")
        except psycopg.Error as error:  # DB가 잠깐 꺼져도 멈추지 않고 다음 주기에 다시 시도
            print(f"DB 저장 실패: {error}")
        time.sleep(INTERVAL - time.time() % INTERVAL)  # 다음 정각 분까지 대기


if __name__ == "__main__":
    main()
