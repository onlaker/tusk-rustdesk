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
        expected_role: &str,
    ) -> Result<Device, String> {
        if pk.len() != 32 {
            return Err("install key must be 32 bytes".into());
        }
        if expected_role != "customer" && expected_role != "engineer" {
            return Err("expected_role must be customer or engineer".into());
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
        // Compare before redeeming so a pack/role mismatch does not burn the code
        // or leave an active device.
        if role != expected_role {
            return Err(format!(
                "activation role {role} does not match this pack ({expected_role})"
            ));
        }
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
        // Conditional redeem + device create in one transaction. Only the UPDATE
        // that actually marks an unused code may proceed to INSERT.
        let redeemed = sqlx::query(
            "UPDATE activation_codes SET used_at = ?, used_pk = ? WHERE code_hash = ? AND used_at IS NULL AND expires_at >= ?",
        )
        .bind(now)
        .bind(&pk_hex)
        .bind(&hash)
        .bind(now)
        .execute(&mut *tx)
        .await
        .map_err(|e| e.to_string())?;
        if redeemed.rows_affected() != 1 {
            return Err("activation code was already used".into());
        }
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

    /// Whether a code is still unused and unexpired. Used by tests after a rolled-back attempt.
    pub async fn code_still_open(&self, code: &str, now: i64) -> Result<bool, String> {
        let hash = hash_code(code);
        let row = sqlx::query(
            "SELECT used_at, expires_at FROM activation_codes WHERE code_hash = ?",
        )
        .bind(hash)
        .fetch_optional(&self.pool)
        .await
        .map_err(|e| e.to_string())?;
        let Some(row) = row else {
            return Ok(false);
        };
        let used: Option<i64> = row.try_get("used_at").ok().flatten();
        let expires: i64 = row.get("expires_at");
        Ok(used.is_none() && now <= expires)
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
    use std::sync::Arc;

    async fn temp_registry(tag: &str) -> (Registry, std::path::PathBuf) {
        let dir = std::env::temp_dir().join(format!(
            "tuskdesk-reg-{}-{}-{}",
            tag,
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let _ = std::fs::create_dir_all(&dir);
        let path = dir.join("devices.sqlite");
        let _ = std::fs::remove_file(&path);
        let reg = Registry::open_path(path.to_str().unwrap()).await.unwrap();
        (reg, path)
    }

    #[hbb_common::tokio::test]
    async fn code_is_one_time_and_role_comes_from_code() {
        let (reg, path) = temp_registry("once").await;
        let code = "ab".repeat(64);
        reg.issue_code("engineer", "laptop", &code, 1_000).await.unwrap();
        let pk = [3u8; 32];
        let device = reg
            .activate(&code, &pk, "ENG001", 1_010, "engineer")
            .await
            .unwrap();
        assert_eq!(device.role, "engineer");
        assert!(reg.is_active_pk(&pk).await);
        let again = reg.activate(&code, &[4u8; 32], "", 1_011, "engineer").await;
        assert!(again.is_err());
        let expired = "cd".repeat(64);
        reg.issue_code("customer", "site", &expired, 1_000).await.unwrap();
        let late = reg
            .activate(
                &expired,
                &[5u8; 32],
                "",
                1_000 + CODE_TTL_SECS + 1,
                "customer",
            )
            .await;
        assert!(late.unwrap_err().contains("expired"));
        assert!(reg.revoke(&device.pk_hex, 2_000).await.unwrap());
        assert!(!reg.is_active_pk(&pk).await);
        let _ = std::fs::remove_file(&path);
    }

    #[hbb_common::tokio::test]
    async fn expected_role_mismatch_rejects_without_device_or_burn() {
        let (reg, path) = temp_registry("role").await;
        let eng_code = "11".repeat(64);
        reg.issue_code("engineer", "eng", &eng_code, 1_000)
            .await
            .unwrap();
        let customer_try = reg
            .activate(&eng_code, &[7u8; 32], "C1", 1_010, "customer")
            .await;
        assert!(customer_try.unwrap_err().contains("does not match"));
        assert!(reg.list_devices().await.unwrap().is_empty());
        assert!(reg.code_still_open(&eng_code, 1_010).await.unwrap());
        let eng = reg
            .activate(&eng_code, &[8u8; 32], "E1", 1_011, "engineer")
            .await
            .unwrap();
        assert_eq!(eng.role, "engineer");
        assert!(reg.is_active_pk(&[8u8; 32]).await);

        let cust_code = "22".repeat(64);
        reg.issue_code("customer", "site", &cust_code, 1_000)
            .await
            .unwrap();
        let engineer_try = reg
            .activate(&cust_code, &[9u8; 32], "E2", 1_012, "engineer")
            .await;
        assert!(engineer_try.unwrap_err().contains("does not match"));
        assert!(reg.code_still_open(&cust_code, 1_012).await.unwrap());
        let cust = reg
            .activate(&cust_code, &[10u8; 32], "C2", 1_013, "customer")
            .await
            .unwrap();
        assert_eq!(cust.role, "customer");
        let _ = std::fs::remove_file(&path);
    }

    #[hbb_common::tokio::test]
    async fn parallel_same_code_yields_one_device() {
        let (reg, path) = temp_registry("race").await;
        let reg = Arc::new(reg);
        let code = "33".repeat(64);
        reg.issue_code("customer", "race", &code, 1_000)
            .await
            .unwrap();
        let a = {
            let reg = reg.clone();
            let code = code.clone();
            hbb_common::tokio::spawn(async move {
                reg.activate(&code, &[1u8; 32], "A", 1_010, "customer").await
            })
        };
        let b = {
            let reg = reg.clone();
            let code = code.clone();
            hbb_common::tokio::spawn(async move {
                reg.activate(&code, &[2u8; 32], "B", 1_010, "customer").await
            })
        };
        let ra = a.await.unwrap();
        let rb = b.await.unwrap();
        let oks = [&ra, &rb].iter().filter(|r| r.is_ok()).count();
        let errs = [&ra, &rb].iter().filter(|r| r.is_err()).count();
        assert_eq!(oks, 1, "exactly one activation must succeed: {ra:?} {rb:?}");
        assert_eq!(errs, 1, "exactly one activation must fail: {ra:?} {rb:?}");
        let devices = reg.list_devices().await.unwrap();
        assert_eq!(devices.len(), 1);
        assert_eq!(devices[0].status, "active");
        assert!(!reg.code_still_open(&code, 1_010).await.unwrap());
        let reuse = reg
            .activate(&code, &[3u8; 32], "C", 1_011, "customer")
            .await;
        assert!(reuse.is_err());
        let _ = std::fs::remove_file(&path);
    }

    #[hbb_common::tokio::test]
    async fn device_insert_failure_rolls_back_code() {
        let (reg, path) = temp_registry("rollback").await;
        let code = "44".repeat(64);
        reg.issue_code("customer", "roll", &code, 1_000)
            .await
            .unwrap();
        sqlx::query(
            "CREATE TRIGGER fail_device BEFORE INSERT ON devices BEGIN SELECT RAISE(FAIL, 'forced insert failure'); END;",
        )
        .execute(&reg.pool)
        .await
        .unwrap();
        let failed = reg
            .activate(&code, &[11u8; 32], "X", 1_010, "customer")
            .await;
        assert!(failed.is_err());
        assert!(reg.list_devices().await.unwrap().is_empty());
        assert!(reg.code_still_open(&code, 1_010).await.unwrap());
        sqlx::query("DROP TRIGGER fail_device")
            .execute(&reg.pool)
            .await
            .unwrap();
        let ok = reg
            .activate(&code, &[11u8; 32], "X", 1_011, "customer")
            .await
            .unwrap();
        assert_eq!(ok.role, "customer");
        let _ = std::fs::remove_file(&path);
    }
}
