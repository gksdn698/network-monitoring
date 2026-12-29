#!/usr/bin/env bash
# 측정 기록을 backups/ 폴더에 파일 하나로 백업한다. 측정은 멈추지 않는다.
set -euo pipefail
umask 077  # 백업 파일은 나만 읽을 수 있게 만든다
cd "$(dirname "$0")/.."

mkdir -p backups
file="backups/network-$(date +%Y%m%d-%H%M%S).dump"

# 도중에 실패한 파일을 정상 백업으로 착각하지 않도록, 끝까지 성공했을 때만 .dump로 이름을 바꾼다.
trap 'rm -f "$file.part"' EXIT
docker compose exec -T db pg_dump -U monitor -d network -Fc > "$file.part"
docker compose exec -T db pg_restore --list < "$file.part" > /dev/null  # 읽을 수 있는 백업인지 확인
mv "$file.part" "$file"

echo "백업 완료: $file ($(du -h "$file" | cut -f1))"
