#!/usr/bin/env bash
# 백업 파일을 시험용 DB에 복구해서 원본과 같은지 비교한다. 원본 DB는 읽기만 한다.
# 사용법: ./scripts/restore-test.sh [백업 파일]   (생략하면 가장 최근 백업)
set -euo pipefail
file="${1:+$(realpath "$1")}"  # 아래에서 폴더를 옮기기 전에 전체 경로로 바꿔 둔다
cd "$(dirname "$0")/.."

mkdir -p backups
if [ -z "$file" ]; then
    file="$(find backups -name 'network-*.dump' | sort | tail -n 1)"
fi
if [ ! -f "$file" ]; then
    echo "백업 파일이 없습니다. 먼저 ./scripts/backup.sh 를 실행하세요."
    exit 1
fi

TEST_DB=network_restore_test

# 두 번째 값부터는 psql에 넘길 옵션이다.
query() {
    local db="$1"
    shift
    docker compose exec -T db psql -U monitor -d "$db" -v ON_ERROR_STOP=1 -qAt "$@" < /dev/null
}
drop_test_db() {
    query postgres -c "SET client_min_messages = warning" -c "DROP DATABASE IF EXISTS $TEST_DB"
}

echo "백업 파일: $file"
drop_test_db
trap drop_test_db EXIT  # 성공하든 실패하든 시험용 DB는 지운다
query postgres -c "CREATE DATABASE $TEST_DB"
docker compose exec -T db pg_restore -U monitor -d "$TEST_DB" --exit-on-error < "$file"

# 백업한 뒤에도 측정은 계속 쌓이므로, 원본에서도 백업에 든 마지막 번호까지만 비교한다.
last_id="$(query "$TEST_DB" -c "SELECT coalesce(max(id), 0) FROM measurements")"
if [ "$last_id" -eq 0 ]; then
    echo "실패: 백업에 측정 기록이 한 건도 없습니다."
    exit 1
fi
count="SELECT count(*) FROM measurements WHERE id <= $last_id"
# 모든 줄의 내용을 이어서 지문(md5) 하나로 만든다. 값이 하나라도 다르면 지문이 달라진다.
hash="SELECT md5(string_agg(md5(m::text), '' ORDER BY id)) FROM measurements m WHERE id <= $last_id"

original_count="$(query network -c "$count")"
restored_count="$(query "$TEST_DB" -c "$count")"
original_hash="$(query network -c "$hash")"
restored_hash="$(query "$TEST_DB" -c "$hash")"

echo "원본 건수: $original_count"
echo "복구 건수: $restored_count"
if [ "$original_count" = "$restored_count" ] && [ "$original_hash" = "$restored_hash" ]; then
    echo "성공: 건수와 내용이 모두 같습니다."
else
    echo "실패: 원본과 백업의 내용이 다릅니다."
    exit 1
fi
