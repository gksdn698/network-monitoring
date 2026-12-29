-- 측정 기록 분석. 원본 기록은 읽기만 합니다.
-- 실행: docker compose exec -T db psql -U monitor -d network < analysis/analysis.sql
\set ON_ERROR_STOP on
\pset footer off
SET timezone = 'Asia/Seoul';

-- 분석 기간. 기록은 계속 쌓이므로, 보고서와 같은 결과가 나오도록 끝을 정해 둔다.
\set start_at '2026-12-28 11:40+09'
\set end_at   '2026-12-29 11:26+09'

-- TEMP VIEW는 이 접속이 끝나면 저절로 사라진다.
-- drill: 와이파이를 일부러 끈 연습 구간이면 true
CREATE TEMP VIEW records AS
SELECT *,
       (measured_at >= '2026-12-28 13:36+09' AND measured_at < '2026-12-28 13:40+09')
    OR (measured_at >= '2026-12-29 10:14+09' AND measured_at < '2026-12-29 10:21+09') AS drill
FROM measurements
WHERE measured_at >= :'start_at' AND measured_at < :'end_at';

-- 한 번에 세 곳을 재서 함께 저장하므로 measured_at이 같은 3건이 측정 1번이다.
CREATE TEMP VIEW rounds AS
SELECT measured_at, lag(measured_at) OVER (ORDER BY measured_at) AS previous_at
FROM (SELECT DISTINCT measured_at FROM records) AS times;

\echo '1. 기록 개요'
SELECT count(*) AS records,
       count(DISTINCT measured_at) AS rounds,
       to_char(min(measured_at), 'MM-DD HH24:MI') AS first,
       to_char(max(measured_at), 'MM-DD HH24:MI') AS last
FROM records;

\echo '2. 측정이 비어 있는 구간 (90초 넘게 벌어진 곳)'
SELECT to_char(previous_at, 'MM-DD HH24:MI:SS') AS last_before,
       to_char(measured_at, 'MM-DD HH24:MI:SS') AS first_after,
       date_trunc('second', measured_at - previous_at) AS gap
FROM rounds
WHERE measured_at - previous_at > interval '90 seconds'
ORDER BY measured_at;

\echo '3. 대상별 성공률 (연습 구간 제외)'
SELECT target,
       count(*) AS total,
       count(*) FILTER (WHERE NOT success) AS failed,
       round(100.0 * count(*) FILTER (WHERE success) / count(*), 2) AS success_pct
FROM records
WHERE NOT drill
GROUP BY target ORDER BY target;

\echo '4. 연습 구간이 아닌데 실패한 기록'
SELECT to_char(measured_at, 'MM-DD HH24:MI:SS') AS time, target, loss_pct, error
FROM records
WHERE NOT success AND NOT drill
ORDER BY id;

\echo '5. 평소 속도(ms): 중앙값(p50)과 느린 쪽 5% 경계(p95)'
SELECT target,
       round(percentile_cont(0.5)  WITHIN GROUP (ORDER BY dns_ms)::numeric)  AS dns_p50,
       round(percentile_cont(0.95) WITHIN GROUP (ORDER BY dns_ms)::numeric)  AS dns_p95,
       round(percentile_cont(0.5)  WITHIN GROUP (ORDER BY tcp_ms)::numeric)  AS tcp_p50,
       round(percentile_cont(0.95) WITHIN GROUP (ORDER BY tcp_ms)::numeric)  AS tcp_p95,
       round(percentile_cont(0.5)  WITHIN GROUP (ORDER BY http_ms)::numeric) AS http_p50,
       round(percentile_cont(0.95) WITHIN GROUP (ORDER BY http_ms)::numeric) AS http_p95
FROM records
WHERE success AND NOT drill
GROUP BY target ORDER BY target;

\echo '6. 세 곳의 TCP 연결이 동시에 평소(중앙값)의 3배를 넘은 측정'
WITH usual AS (
    SELECT target, percentile_cont(0.5) WITHIN GROUP (ORDER BY tcp_ms) AS tcp_p50
    FROM records WHERE success AND NOT drill
    GROUP BY target
)
SELECT to_char(measured_at, 'MM-DD HH24:MI:SS') AS time,
       round(max(tcp_ms) FILTER (WHERE target = 'www.google.com')::numeric) AS google_tcp,
       round(max(tcp_ms) FILTER (WHERE target = 'www.naver.com')::numeric)  AS naver_tcp,
       round(max(tcp_ms) FILTER (WHERE target = '8.8.8.8')::numeric)        AS dns_server_tcp
FROM records JOIN usual USING (target)
WHERE NOT drill
GROUP BY measured_at
HAVING count(*) FILTER (WHERE tcp_ms > 3 * tcp_p50) = 3
ORDER BY measured_at;

\echo '7. 12월 28일 12:13 ~ 12:19 자세히 보기(ms)'
SELECT to_char(measured_at, 'HH24:MI:SS') AS time, target,
       round(dns_ms::numeric) AS dns, round(tcp_ms::numeric) AS tcp, round(http_ms::numeric) AS http
FROM records
WHERE measured_at >= '2026-12-28 12:13+09' AND measured_at < '2026-12-28 12:20+09'
ORDER BY id;

\echo '8. TCP 연결이 500ms 넘게 걸린 기록'
SELECT to_char(measured_at, 'MM-DD HH24:MI:SS') AS time, target,
       round(tcp_ms::numeric) AS tcp, round(http_ms::numeric) AS http
FROM records
WHERE tcp_ms > 500 AND NOT drill
ORDER BY id;

\echo '9. ping 손실률별 측정 횟수 (연습 구간 제외, 한 번에 5개씩 보냄)'
SELECT target, loss_pct, count(*)
FROM records
WHERE loss_pct IS NOT NULL AND NOT drill
GROUP BY target, loss_pct ORDER BY target, loss_pct;

\echo '10. 시간대별 중앙값(ms, 연습 구간 제외)'
SELECT to_char(date_trunc('hour', measured_at), 'MM-DD HH24"시"') AS hour,
       count(DISTINCT measured_at) AS rounds,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY tcp_ms)  FILTER (WHERE target = 'www.google.com')::numeric) AS google_tcp,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY http_ms) FILTER (WHERE target = 'www.google.com')::numeric) AS google_http,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY tcp_ms)  FILTER (WHERE target = 'www.naver.com')::numeric)  AS naver_tcp,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY http_ms) FILTER (WHERE target = 'www.naver.com')::numeric)  AS naver_http,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY tcp_ms)  FILTER (WHERE target = '8.8.8.8')::numeric)        AS dns_server_tcp
FROM records
WHERE NOT drill
GROUP BY date_trunc('hour', measured_at)
ORDER BY date_trunc('hour', measured_at);

\echo '11. 네이버: ping 응답이 있던 때와 없던 때의 DNS 시간(ms)'
SELECT CASE WHEN loss_pct < 100 THEN '응답 있음' ELSE '응답 없음' END AS ping,
       count(*) AS rounds,
       round(min(dns_ms)::numeric) AS dns_min,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY dns_ms)::numeric) AS dns_p50,
       count(*) FILTER (WHERE dns_ms >= 40) AS dns_40ms_or_more
FROM records
WHERE target = 'www.naver.com' AND loss_pct IS NOT NULL AND NOT drill
GROUP BY 1 ORDER BY 1;
