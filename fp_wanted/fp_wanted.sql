-- Optional: the resource creates this table itself on first start.
CREATE TABLE IF NOT EXISTS fp_wanted (
    id INT AUTO_INCREMENT PRIMARY KEY,
    kind VARCHAR(8) NOT NULL DEFAULT 'player',
    citizenid VARCHAR(50) NULL,
    name VARCHAR(100) NOT NULL,
    tier TINYINT NOT NULL DEFAULT 1,
    bounty INT NOT NULL DEFAULT 0,
    reason VARCHAR(200) NOT NULL,
    added_by VARCHAR(100) NOT NULL,
    added_by_cid VARCHAR(50) NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status VARCHAR(12) NOT NULL DEFAULT 'active',
    closed_at TIMESTAMP NULL,
    closed_by VARCHAR(100) NULL,
    closed_reason VARCHAR(200) NULL,
    last_label VARCHAR(100) NULL,
    last_x DOUBLE NULL,
    last_y DOUBLE NULL,
    last_z DOUBLE NULL,
    last_at BIGINT NULL,
    INDEX idx_fp_wanted_status (status),
    INDEX idx_fp_wanted_cid (citizenid)
);
