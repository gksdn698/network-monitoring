FROM python:3.13-slim

# 기본 이미지에는 ping 명령이 없어서 설치한다
RUN apt-get update \
    && apt-get install -y --no-install-recommends iputils-ping \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY collector.py .

# print 내용이 docker compose logs에 바로 보이게 한다
ENV PYTHONUNBUFFERED=1
CMD ["python", "collector.py"]
