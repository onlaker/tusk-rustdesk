//! SQLite device registry beside hbbs. Hub Postgres is not used.

use sha2::{Digest, Sha256};
use sqlx::{sqlite::SqlitePoolOptions, Row, SqlitePool};
use std::path::Path;

pub const CODE_TTL_SECS: i64 = 8 * 60 * 60;

#[derive(Clone, Debug)]
pub struct Device {
    pub pk_hex: String,
    pub role: String,
    pub label: String,
    pub rustdesk_id: String,
    pub status: String,
}

#[derive(Clone)]
pub struct Registry {
    pool: SqlitePool,
}

fn db_path() -> String {
    std::env::var("TUSKDESK_REGISTRY").unwrap_or_else(|_| "devices.sqlite".to_owned())
}

pub fn hash_code(code: &str) -> String {
    let mut h = Sha256::new();
    h.update(code.as_bytes());
    hex::encode(h.finalize())
}

pub fn pk_hex(pk: &[u8]) -> String {
    hex::encode(pk)
}

impl Registry {
    pub async fn open() -> Result<Self, sqlx::Error> {
        Self::open_path(&db_path()).await
    }

    pub async fn open_path(path: &str) -> Result<Self, sqlx::Error> {
        if let Some(parent) = Path::new(path).parent() {
            if !parent.as_os_str().is_empty() {
                let _ = std::fs::create_dir_all(parent);
            }
        }
        let url = format!("sqlite://{}?mode=rwc", path);
        let pool = SqlitePoolOptions::new()
            .max_connections(4)
            .connect(&url)
            .await?;
        sqlx::query("PRAGMA journal_mode=WAL;").execute(&pool).await?;
        sqlx::query("PRAGMA busy_timeout=5000;").execute(&pool).await?;
        sqlx::query(
            "CREATE TABLE IF NOT EXISTS activation_codes (
                code_hash TEXT PRIMARY KEY,
                role TEXT NOT NULL,
                label TEXT NOT NULL DEFAULT '',
                expires_at INTEGER NOT NULL,
                used_at INTEGER,
                used_pk TEXT
            );",
        )
        .execute(&pool)
        .await?;
        sqlx::query(
            "CREATE TABLE IF NOT EXISTS devices (
                pk_hex TEXT PRIMARY KEY,
                role TEXT NOT NULL,
                label TEXT NOT NULL DEFAULT '',
                rustdesk_id TEXT NOT NULL DEFAULT '',
                status TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                revoked_at INTEGER
            );",
        )
        .execute(&pool)
        .await?;
        Ok(Self { pool })
    }

    pub async fn issue_code(&self, role: &str, label: &str, code: &str, now: i64) -> Result<(), String> {
        if role != "customer" && role != "engineer" {
            return Err("role must be customer or engineer".into());
        }
        let hash = hash_code(code);
        sqlx::query(
            "INSERT INTO activation_codes (code_hash, role, label, expires_at) VALUES (?, ?, ?, ?)",
        )
        .bind(hash)
        .bind(role)
        .bind(label)
        .bind(now + CODE_TTL_SECS)
        .execute(&self.pool)
        .await
        .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub async fn activate(
        &self,
        code: &str,
        pk: &[u8],
        rustdesk_id: &str,
        now: i64,
    ) -> Result<Device, String> {
        if pk.len() != 32 {
            return Err("install key must be 32 bytes".into());
        }
        let hash = hash_code(code);
        let mut tx = self.pool.begin().await.map_err(|e| e.to_string())?;
        let row = sqlx::query(
            "SELECT role, label, expires_at, used_at FROM activation_codes WHERE code_hash = ?",
        )
        .bind(&hash)
        .fetch_optional(&mut *tx)
        .await
        .map_err(|e| e.to_string())?;
        let Some(row) = row else {
            return Err("activation code is not valid".into());
        };
        let used: Option<i64> = row.try_get("used_at").ok().flatten();
        if used.is_some() {
            return Err("activation code was already used".into());
        }
        let expires: i64 = row.get("expires_at");
        if now > expires {
            return Err("activation code has expired".into());
        }
        let role: String = row.get("role");
        let label: String = row.get("label");
        let pk_hex = pk_hex(pk);
        let existing = sqlx::query("SELECT status FROM devices WHERE pk_hex = ?")
            .bind(&pk_hex)
            .fetch_optional(&mut *tx)
            .await
            .map_err(|e| e.to_string())?;
        if let Some(existing) = existing {
            let status: String = existing.get("status");
            if status == "active" {
                return Err("this installation is already activated".into());
            }
            return Err("this installation was revoked".into());
        }
        sqlx::query(
            "UPDATE activation_codes SET used_at = ?, used_pk = ? WHERE code_hash = ? AND used_at IS NULL",
        )
        .bind(now)
        .bind(&pk_hex)
        .bind(&hash)
        .execute(&mut *tx)
        .await
        .map_err(|e| e.to_string())?;
        sqlx::query(
            "INSERT INTO devices (pk_hex, role, label, rustdesk_id, status, created_at) VALUES (?, ?, ?, ?, 'active', ?)",
        )
        .bind(&pk_hex)
        .bind(&role)
        .bind(&label)
        .bind(rustdesk_id)
        .bind(now)
        .execute(&mut *tx)
        .await
        .map_err(|e| e.to_string())?;
        tx.commit().await.map_err(|e| e.to_string())?;
        Ok(Device {
            pk_hex,
            role,
            label,
            rustdesk_id: rustdesk_id.to_owned(),
            status: "active".into(),
        })
    }

    pub async fn device_by_pk(&self, pk: &[u8]) -> Option<Device> {
        let row = sqlx::query(
            "SELECT pk_hex, role, label, rustdesk_id, status FROM devices WHERE pk_hex = ?",
        )
        .bind(pk_hex(pk))
        .fetch_optional(&self.pool)
        .await
        .ok()
        .flatten()?;
        Some(Device {
            pk_hex: row.get("pk_hex"),
            role: row.get("role"),
            label: row.get("label"),
            rustdesk_id: row.get("rustdesk_id"),
            status: row.get("status"),
        })
    }

    pub async fn is_active_pk(&self, pk: &[u8]) -> bool {
        matches!(self.device_by_pk(pk).await, Some(d) if d.status == "active")
    }

    pub async fn pk_for_id(&self, rustdesk_id: &str) -> Option<Vec<u8>> {
        if rustdesk_id.is_empty() {
            return None;
        }
        let row = sqlx::query(
            "SELECT pk_hex FROM devices WHERE rustdesk_id = ? AND status = 'active' LIMIT 1",
        )
        .bind(rustdesk_id)
        .fetch_optional(&self.pool)
        .await
        .ok()
        .flatten()?;
        let hex_pk: String = row.get("pk_hex");
        hex::decode(hex_pk).ok()
    }

    pub async fn bind_id(&self, pk: &[u8], rustdesk_id: &str) -> Result<(), String> {
        if rustdesk_id.is_empty() {
            return Ok(());
        }
        let pk_hex = pk_hex(pk);
        if let Some(other) = self.pk_for_id(rustdesk_id).await {
            if other != pk {
                return Err("rustdesk id is bound to another installation".into());
            }
        }
        sqlx::query("UPDATE devices SET rustdesk_id = ? WHERE pk_hex = ? AND status = 'active'")
            .bind(rustdesk_id)
            .bind(pk_hex)
            .execute(&self.pool)
            .await
            .map_err(|e| e.to_string())?;
        Ok(())
    }

    pub async fn revoke(&self, pk_hex: &str, now: i64) -> Result<bool, String> {
        let res = sqlx::query(
            "UPDATE devices SET status = 'revoked', revoked_at = ? WHERE pk_hex = ? AND status = 'active'",
        )
        .bind(now)
        .bind(pk_hex)
        .execute(&self.pool)
        .await
        .map_err(|e| e.to_string())?;
        Ok(res.rows_affected() > 0)
    }

    pub async fn revoke_id(&self, rustdesk_id: &str, now: i64) -> Result<bool, String> {
        let res = sqlx::query(
            "UPDATE devices SET status = 'revoked', revoked_at = ? WHERE rustdesk_id = ? AND status = 'active'",
        )
        .bind(now)
        .bind(rustdesk_id)
        .execute(&self.pool)
        .await
        .map_err(|e| e.to_string())?;
        Ok(res.rows_affected() > 0)
    }

    pub async fn list_devices(&self) -> Result<Vec<Device>, String> {
        let rows = sqlx::query(
            "SELECT pk_hex, role, label, rustdesk_id, status FROM devices ORDER BY created_at",
        )
        .fetch_all(&self.pool)
        .await
        .map_err(|e| e.to_string())?;
        Ok(rows
            .into_iter()
            .map(|row| Device {
                pk_hex: row.get("pk_hex"),
                role: row.get("role"),
                label: row.get("label"),
                rustdesk_id: row.get("rustdesk_id"),
                status: row.get("status"),
            })
            .collect())
    }

    pub async fn revoked_pks(&self) -> Vec<String> {
        let rows = sqlx::query("SELECT pk_hex FROM devices WHERE status = 'revoked'")
            .fetch_all(&self.pool)
            .await
            .unwrap_or_default();
        rows.into_iter().map(|r| r.get::<String, _>("pk_hex")).collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[hbb_common::tokio::test]
    async fn code_is_one_time_and_role_comes_from_code() {
        let dir = std::env::temp_dir().join(format!("tuskdesk-reg-{}", std::process::id()));
        let _ = std::fs::create_dir_all(&dir);
        let path = dir.join("devices.sqlite");
        let _ = std::fs::remove_file(&path);
        let reg = Registry::open_path(path.to_str().unwrap()).await.unwrap();
        let code = "ab".repeat(64);
        reg.issue_code("engineer", "laptop", &code, 1_000).await.unwrap();
        let pk = [3u8; 32];
        let device = reg.activate(&code, &pk, "ENG001", 1_010).await.unwrap();
        assert_eq!(device.role, "engineer");
        assert!(reg.is_active_pk(&pk).await);
        let again = reg.activate(&code, &[4u8; 32], "", 1_011).await;
        assert!(again.is_err());
        let expired = "cd".repeat(64);
        reg.issue_code("customer", "site", &expired, 1_000).await.unwrap();
        let late = reg
            .activate(&expired, &[5u8; 32], "", 1_000 + CODE_TTL_SECS + 1)
            .await;
        assert!(late.unwrap_err().contains("expired"));
        assert!(reg.revoke(&device.pk_hex, 2_000).await.unwrap());
        assert!(!reg.is_active_pk(&pk).await);
        let _ = std::fs::remove_file(&path);
    }
}
