//! Short-lived relay grants signed by the grant key in the data directory.

use super::envelope::now_secs;
use sodiumoxide::crypto::sign;

pub const GRANT_TTL_SECS: u64 = 60;
const GRANT_MAGIC: &[u8; 4] = b"TDG1";

#[derive(Clone)]
pub struct GrantKey {
    pub pk: sign::PublicKey,
    pub sk: sign::SecretKey,
}

fn grant_path() -> String {
    std::env::var("TUSKDESK_GRANT_KEY").unwrap_or_else(|_| "grant_ed25519".to_owned())
}

pub fn load_or_create_grant_key() -> GrantKey {
    let path = grant_path();
    if let Ok(raw) = std::fs::read(&path) {
        if raw.len() == sign::SECRETKEYBYTES {
            let sk = sign::SecretKey::from_slice(&raw).expect("grant key");
            let pk = sign::PublicKey::from_slice(&raw[32..]).expect("grant pk");
            return GrantKey { pk, sk };
        }
        panic!("malformed grant key file");
    }
    let (pk, sk) = sign::gen_keypair();
    std::fs::write(&path, &sk.0).expect("write grant key");
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o600));
    }
    let pub_path = format!("{}.pub", path);
    let _ = std::fs::write(pub_path, base64::encode(pk.0));
    GrantKey { pk, sk }
}

pub fn load_grant_public() -> sign::PublicKey {
    load_or_create_grant_key().pk
}

fn grant_body(uuid: &str, pk: &[u8; 32], expiry: u64, role: u8) -> Vec<u8> {
    let mut body = Vec::new();
    body.extend_from_slice(GRANT_MAGIC);
    let ub = uuid.as_bytes();
    body.extend_from_slice(&(ub.len() as u16).to_be_bytes());
    body.extend_from_slice(ub);
    body.extend_from_slice(pk);
    body.extend_from_slice(&expiry.to_be_bytes());
    body.push(role);
    body
}

pub fn mint_grant(key: &GrantKey, uuid: &str, pk: &[u8; 32], role: &str) -> Vec<u8> {
    let expiry = now_secs() + GRANT_TTL_SECS;
    let role_b = if role == "engineer" { 2 } else { 1 };
    let body = grant_body(uuid, pk, expiry, role_b);
    let sig = sign::sign_detached(&body, &key.sk);
    let mut out = body;
    out.extend_from_slice(&sig.to_bytes());
    out
}

#[derive(Debug, Clone)]
pub struct Grant {
    pub uuid: String,
    pub pk: [u8; 32],
    pub expiry: u64,
    pub role: u8,
}

pub fn verify_grant(pk: &sign::PublicKey, grant: &[u8], expect_uuid: &str) -> Option<Grant> {
    if grant.len() < 4 + 2 + 32 + 8 + 1 + 64 || &grant[..4] != GRANT_MAGIC {
        return None;
    }
    let sig_at = grant.len() - 64;
    let body = &grant[..sig_at];
    let sig = sign::Signature::from_bytes(&grant[sig_at..]).ok()?;
    if !sign::verify_detached(&sig, body, pk) {
        return None;
    }
    let mut ulen = [0u8; 2];
    ulen.copy_from_slice(&body[4..6]);
    let ulen = u16::from_be_bytes(ulen) as usize;
    if body.len() != 6 + ulen + 32 + 8 + 1 {
        return None;
    }
    let uuid = std::str::from_utf8(&body[6..6 + ulen]).ok()?.to_owned();
    if uuid != expect_uuid {
        return None;
    }
    let mut install = [0u8; 32];
    install.copy_from_slice(&body[6 + ulen..6 + ulen + 32]);
    let mut exp = [0u8; 8];
    exp.copy_from_slice(&body[6 + ulen + 32..6 + ulen + 40]);
    let expiry = u64::from_be_bytes(exp);
    if now_secs() > expiry {
        return None;
    }
    let role = body[6 + ulen + 40];
    Some(Grant {
        uuid,
        pk: install,
        expiry,
        role,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn grant_binds_uuid_and_expires() {
        let _ = sodiumoxide::init();
        let (pk, sk) = sign::gen_keypair();
        let key = GrantKey { pk, sk };
        let install = [8u8; 32];
        let grant = mint_grant(&key, "uuid-1", &install, "customer");
        let parsed = verify_grant(&key.pk, &grant, "uuid-1").unwrap();
        assert_eq!(parsed.pk, install);
        assert!(verify_grant(&key.pk, &grant, "other").is_none());
        let mut bad = grant.clone();
        let last = bad.len() - 1;
        bad[last] ^= 1;
        assert!(verify_grant(&key.pk, &bad, "uuid-1").is_none());
    }
}
