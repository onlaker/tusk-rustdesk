//! Tuskdesk control-channel envelope. Stock protobuf frames are rejected.

use sodiumoxide::crypto::sign;
use std::time::{SystemTime, UNIX_EPOCH};

pub const MAGIC: &[u8; 4] = b"TD03";
pub const KIND_HELLO: u8 = 1;
pub const KIND_CHALLENGE: u8 = 2;
pub const KIND_PROOF: u8 = 3;
pub const KIND_SIGNED: u8 = 4;
pub const KIND_REJECT: u8 = 5;
pub const KIND_RELAY: u8 = 6;

pub const PK_LEN: usize = 32;
pub const NONCE_LEN: usize = 32;
pub const SIG_LEN: usize = 64;
pub const TS_SKEW_SECS: u64 = 120;

pub fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

pub fn is_envelope(buf: &[u8]) -> bool {
    buf.len() >= 5 && &buf[..4] == MAGIC
}

fn put_u32(out: &mut Vec<u8>, n: u32) {
    out.extend_from_slice(&n.to_be_bytes());
}

fn read_u32(buf: &[u8], at: usize) -> Option<(u32, usize)> {
    if buf.len() < at + 4 {
        return None;
    }
    let mut b = [0u8; 4];
    b.copy_from_slice(&buf[at..at + 4]);
    Some((u32::from_be_bytes(b), at + 4))
}

fn read_u64(buf: &[u8], at: usize) -> Option<(u64, usize)> {
    if buf.len() < at + 8 {
        return None;
    }
    let mut b = [0u8; 8];
    b.copy_from_slice(&buf[at..at + 8]);
    Some((u64::from_be_bytes(b), at + 8))
}

pub fn encode_hello(pk: &[u8; PK_LEN]) -> Vec<u8> {
    let mut out = Vec::with_capacity(4 + 1 + PK_LEN);
    out.extend_from_slice(MAGIC);
    out.push(KIND_HELLO);
    out.extend_from_slice(pk);
    out
}

pub fn decode_hello(buf: &[u8]) -> Option<[u8; PK_LEN]> {
    if !is_envelope(buf) || buf[4] != KIND_HELLO || buf.len() != 5 + PK_LEN {
        return None;
    }
    let mut pk = [0u8; PK_LEN];
    pk.copy_from_slice(&buf[5..]);
    Some(pk)
}

pub fn encode_challenge(nonce: &[u8; NONCE_LEN], sk: &sign::SecretKey) -> Vec<u8> {
    let mut msg = b"td-challenge".to_vec();
    msg.extend_from_slice(nonce);
    let sig = sign::sign_detached(&msg, sk);
    let mut out = Vec::with_capacity(5 + NONCE_LEN + SIG_LEN);
    out.extend_from_slice(MAGIC);
    out.push(KIND_CHALLENGE);
    out.extend_from_slice(nonce);
    out.extend_from_slice(&sig.to_bytes());
    out
}

pub fn decode_challenge(buf: &[u8], server_pk: &sign::PublicKey) -> Option<[u8; NONCE_LEN]> {
    if !is_envelope(buf) || buf[4] != KIND_CHALLENGE || buf.len() != 5 + NONCE_LEN + SIG_LEN {
        return None;
    }
    let mut nonce = [0u8; NONCE_LEN];
    nonce.copy_from_slice(&buf[5..5 + NONCE_LEN]);
    let sig = sign::Signature::from_bytes(&buf[5 + NONCE_LEN..]).ok()?;
    let mut msg = b"td-challenge".to_vec();
    msg.extend_from_slice(&nonce);
    if !sign::verify_detached(&sig, &msg, server_pk) {
        return None;
    }
    Some(nonce)
}

pub fn proof_message(nonce: &[u8; NONCE_LEN], pk: &[u8; PK_LEN]) -> Vec<u8> {
    let mut msg = b"td-proof".to_vec();
    msg.extend_from_slice(nonce);
    msg.extend_from_slice(pk);
    msg
}

pub fn encode_proof(pk: &[u8; PK_LEN], nonce: &[u8; NONCE_LEN], sk: &sign::SecretKey) -> Vec<u8> {
    let sig = sign::sign_detached(&proof_message(nonce, pk), sk);
    let mut out = Vec::with_capacity(5 + PK_LEN + NONCE_LEN + SIG_LEN);
    out.extend_from_slice(MAGIC);
    out.push(KIND_PROOF);
    out.extend_from_slice(pk);
    out.extend_from_slice(nonce);
    out.extend_from_slice(&sig.to_bytes());
    out
}

pub fn decode_proof(buf: &[u8]) -> Option<([u8; PK_LEN], [u8; NONCE_LEN], sign::Signature)> {
    let need = 5 + PK_LEN + NONCE_LEN + SIG_LEN;
    if !is_envelope(buf) || buf[4] != KIND_PROOF || buf.len() != need {
        return None;
    }
    let mut pk = [0u8; PK_LEN];
    pk.copy_from_slice(&buf[5..5 + PK_LEN]);
    let mut nonce = [0u8; NONCE_LEN];
    nonce.copy_from_slice(&buf[5 + PK_LEN..5 + PK_LEN + NONCE_LEN]);
    let sig = sign::Signature::from_bytes(&buf[5 + PK_LEN + NONCE_LEN..]).ok()?;
    Some((pk, nonce, sig))
}

pub fn verify_proof(
    pk: &[u8; PK_LEN],
    nonce: &[u8; NONCE_LEN],
    sig: &sign::Signature,
) -> bool {
    let Some(public) = sign::PublicKey::from_slice(pk) else {
        return false;
    };
    sign::verify_detached(sig, &proof_message(nonce, pk), &public)
}

fn signed_client_message(ts: u64, nonce: &[u8; NONCE_LEN], inner: &[u8]) -> Vec<u8> {
    let mut msg = b"td-signed".to_vec();
    msg.extend_from_slice(&ts.to_be_bytes());
    msg.extend_from_slice(nonce);
    msg.extend_from_slice(inner);
    msg
}

pub fn encode_client_signed(
    pk: &[u8; PK_LEN],
    nonce: &[u8; NONCE_LEN],
    inner: &[u8],
    sk: &sign::SecretKey,
) -> Vec<u8> {
    let ts = now_secs();
    let sig = sign::sign_detached(&signed_client_message(ts, nonce, inner), sk);
    let mut out = Vec::new();
    out.extend_from_slice(MAGIC);
    out.push(KIND_SIGNED);
    out.push(1); // client
    out.extend_from_slice(pk);
    out.extend_from_slice(&ts.to_be_bytes());
    out.extend_from_slice(nonce);
    out.extend_from_slice(&sig.to_bytes());
    put_u32(&mut out, inner.len() as u32);
    out.extend_from_slice(inner);
    out
}

pub struct ClientSigned {
    pub pk: [u8; PK_LEN],
    pub nonce: [u8; NONCE_LEN],
    pub inner: Vec<u8>,
}

pub fn decode_client_signed(buf: &[u8]) -> Option<ClientSigned> {
    if !is_envelope(buf) || buf[4] != KIND_SIGNED || buf.len() < 6 {
        return None;
    }
    if buf[5] != 1 {
        return None;
    }
    let mut at = 6;
    if buf.len() < at + PK_LEN {
        return None;
    }
    let mut pk = [0u8; PK_LEN];
    pk.copy_from_slice(&buf[at..at + PK_LEN]);
    at += PK_LEN;
    let (ts, next) = read_u64(buf, at)?;
    at = next;
    if buf.len() < at + NONCE_LEN + SIG_LEN {
        return None;
    }
    let mut nonce = [0u8; NONCE_LEN];
    nonce.copy_from_slice(&buf[at..at + NONCE_LEN]);
    at += NONCE_LEN;
    let sig = sign::Signature::from_bytes(&buf[at..at + SIG_LEN]).ok()?;
    at += SIG_LEN;
    let (len, next) = read_u32(buf, at)?;
    at = next;
    if buf.len() != at + len as usize {
        return None;
    }
    let inner = buf[at..].to_vec();
    let now = now_secs();
    if ts.abs_diff(now) > TS_SKEW_SECS {
        return None;
    }
    let public = sign::PublicKey::from_slice(&pk)?;
    if !sign::verify_detached(&sig, &signed_client_message(ts, &nonce, &inner), &public) {
        return None;
    }
    Some(ClientSigned { pk, nonce, inner })
}

fn signed_server_message(ts: u64, inner: &[u8], extra: &[u8]) -> Vec<u8> {
    let mut msg = b"td-server".to_vec();
    msg.extend_from_slice(&ts.to_be_bytes());
    msg.extend_from_slice(inner);
    msg.extend_from_slice(extra);
    msg
}

pub fn encode_server_signed(inner: &[u8], extra: &[u8], sk: &sign::SecretKey) -> Vec<u8> {
    let ts = now_secs();
    let sig = sign::sign_detached(&signed_server_message(ts, inner, extra), sk);
    let mut out = Vec::new();
    out.extend_from_slice(MAGIC);
    out.push(KIND_SIGNED);
    out.push(2); // server
    out.extend_from_slice(&ts.to_be_bytes());
    out.extend_from_slice(&sig.to_bytes());
    put_u32(&mut out, inner.len() as u32);
    out.extend_from_slice(inner);
    put_u32(&mut out, extra.len() as u32);
    out.extend_from_slice(extra);
    out
}

pub struct ServerSigned {
    pub inner: Vec<u8>,
    pub extra: Vec<u8>,
}

pub fn decode_server_signed(buf: &[u8], server_pk: &sign::PublicKey) -> Option<ServerSigned> {
    if !is_envelope(buf) || buf[4] != KIND_SIGNED || buf.len() < 6 || buf[5] != 2 {
        return None;
    }
    let mut at = 6;
    let (ts, next) = read_u64(buf, at)?;
    at = next;
    if buf.len() < at + SIG_LEN {
        return None;
    }
    let sig = sign::Signature::from_bytes(&buf[at..at + SIG_LEN]).ok()?;
    at += SIG_LEN;
    let (ilen, next) = read_u32(buf, at)?;
    at = next;
    if buf.len() < at + ilen as usize {
        return None;
    }
    let inner = buf[at..at + ilen as usize].to_vec();
    at += ilen as usize;
    let (elen, next) = read_u32(buf, at)?;
    at = next;
    if buf.len() != at + elen as usize {
        return None;
    }
    let extra = buf[at..].to_vec();
    if ts.abs_diff(now_secs()) > TS_SKEW_SECS {
        return None;
    }
    if !sign::verify_detached(&sig, &signed_server_message(ts, &inner, &extra), server_pk) {
        return None;
    }
    Some(ServerSigned { inner, extra })
}

pub fn encode_reject(reason: &str) -> Vec<u8> {
    let bytes = reason.as_bytes();
    let mut out = Vec::new();
    out.extend_from_slice(MAGIC);
    out.push(KIND_REJECT);
    let n = bytes.len().min(u16::MAX as usize) as u16;
    out.extend_from_slice(&n.to_be_bytes());
    out.extend_from_slice(&bytes[..n as usize]);
    out
}

pub fn encode_relay(grant: &[u8], inner: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(MAGIC);
    out.push(KIND_RELAY);
    put_u32(&mut out, grant.len() as u32);
    out.extend_from_slice(grant);
    put_u32(&mut out, inner.len() as u32);
    out.extend_from_slice(inner);
    out
}

pub fn decode_relay(buf: &[u8]) -> Option<(Vec<u8>, Vec<u8>)> {
    if !is_envelope(buf) || buf[4] != KIND_RELAY {
        return None;
    }
    let (glen, at) = read_u32(buf, 5)?;
    if buf.len() < at + glen as usize {
        return None;
    }
    let grant = buf[at..at + glen as usize].to_vec();
    let (ilen, at) = read_u32(buf, at + glen as usize)?;
    if buf.len() != at + ilen as usize {
        return None;
    }
    Some((grant, buf[at..].to_vec()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hello_roundtrip_and_stock_rejected() {
        let _ = sodiumoxide::init();
        let pk = [7u8; 32];
        let frame = encode_hello(&pk);
        assert_eq!(decode_hello(&frame).unwrap(), pk);
        assert!(!is_envelope(&[0x0a, 0x00]));
        assert!(decode_hello(b"RegisterPeer").is_none());
    }

    #[test]
    fn challenge_proof_and_signed_roundtrip() {
        let _ = sodiumoxide::init();
        let (spk, ssk) = sign::gen_keypair();
        let (cpk, csk) = sign::gen_keypair();
        let nonce = [9u8; 32];
        let challenge = encode_challenge(&nonce, &ssk);
        assert_eq!(decode_challenge(&challenge, &spk).unwrap(), nonce);
        let proof = encode_proof(&cpk.0, &nonce, &csk);
        let (pk, got, sig) = decode_proof(&proof).unwrap();
        assert_eq!(pk, cpk.0);
        assert_eq!(got, nonce);
        assert!(verify_proof(&pk, &got, &sig));

        let inner = b"protobuf-bytes";
        let signed = encode_client_signed(&cpk.0, &nonce, inner, &csk);
        let decoded = decode_client_signed(&signed).unwrap();
        assert_eq!(decoded.inner, inner);
        assert_eq!(decoded.pk, cpk.0);

        let server = encode_server_signed(inner, b"grant", &ssk);
        let decoded = decode_server_signed(&server, &spk).unwrap();
        assert_eq!(decoded.inner, inner);
        assert_eq!(decoded.extra, b"grant");
    }

    #[test]
    fn relay_frame_roundtrip() {
        let frame = encode_relay(b"grant-bytes", b"request");
        let (g, inner) = decode_relay(&frame).unwrap();
        assert_eq!(g, b"grant-bytes");
        assert_eq!(inner, b"request");
    }
}
