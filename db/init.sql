CREATE TABLE measurements (
    id          BIGSERIAL PRIMARY KEY,
    measured_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    target      TEXT NOT NULL,
    ping_ms     REAL,
    loss_pct    REAL,
    dns_ms      REAL,
    tcp_ms      REAL,
    http_ms     REAL,
    success     BOOLEAN NOT NULL,
    error       TEXT
);
CREATE INDEX idx_target_time ON measurements (target, measured_at);
