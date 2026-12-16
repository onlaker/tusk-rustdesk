//! Per-connection and per-UDP-address admission state.

use super::envelope::{self, NONCE_LEN, PK_LEN};
use super::grant::{self, GrantKey};
use super::registry::Registry;
use sodiumoxide::crypto::sign;
use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::Arc;
use std::time::{Duration, Instant};
use hbb_common::tokio::sync::Mutex;

const CHALLENGE_TTL: Duration = Duration::from_secs(30);
const SESSION_TTL: Duration = Duration::from_secs(180);

#[derive(Clone)]
struct Pending {
    pk: [u8; PK_LEN],
    nonce: [u8; NONCE_LEN],
    at: Instant,
}

#[derive(Clone)]
struct Session {
    pk: [u8; PK_LEN],
    nonce: [u8; NONCE_LEN],
    at: Instant,
}

pub struct Gate {
    pub registry: Registry,
    pub server_sk: sign::SecretKey,
    pub server_pk: sign::PublicKey,
    pub grant: GrantKey,
    pending_udp: Mutex<HashMap<SocketAddr, Pending>>,
    sessions_udp: Mutex<HashMap<SocketAddr, Session>>,
    tcp_pk: Mutex<HashMap<SocketAddr, [u8; PK_LEN]>>,
}

impl Gate {
    pub async fn start(server_sk: sign::SecretKey) -> Self {
        let _ = sodiumoxide::init();
        let mut pk_bytes = [0u8; 32];
        pk_bytes.copy_from_slice(&server_sk.0[32..]);
        let server_pk = sign::PublicKey(pk_bytes);
        let registry = Registry::open().await.expect("open device registry");
        let grant = grant::load_or_create_grant_key();
        Self {
            registry,
            server_sk,
            server_pk,
            grant,
            pending_udp: Mutex::new(HashMap::new()),
            sessions_udp: Mutex::new(HashMap::new()),
            tcp_pk: Mutex::new(HashMap::new()),
        }
    }

    pub fn wrap_server(&self, inner: &[u8], extra: &[u8]) -> Vec<u8> {
        envelope::encode_server_signed(inner, extra, &self.server_sk)
    }

    pub async fn udp_handle(&self, addr: SocketAddr, buf: &[u8]) -> UdpAction {
        self.gc().await;
        if let Some(pk) = envelope::decode_hello(buf) {
            if !self.registry.is_active_pk(&pk).await {
                return UdpAction::Reply(envelope::encode_reject("installation is not admitted"));
            }
            let nonce = random_nonce();
            self.pending_udp.lock().await.insert(
                addr,
                Pending {
                    pk,
                    nonce,
                    at: Instant::now(),
                },
            );
            return UdpAction::Reply(envelope::encode_challenge(&nonce, &self.server_sk));
        }
        if let Some((pk, nonce, sig)) = envelope::decode_proof(buf) {
            let pending = self.pending_udp.lock().await.get(&addr).cloned();
            let Some(pending) = pending else {
                return UdpAction::Drop;
            };
            if pending.pk != pk || pending.nonce != nonce || pending.at.elapsed() > CHALLENGE_TTL {
                return UdpAction::Drop;
            }
            if !envelope::verify_proof(&pk, &nonce, &sig) {
                return UdpAction::Drop;
            }
            if !self.registry.is_active_pk(&pk).await {
                return UdpAction::Reply(envelope::encode_reject("installation is not admitted"));
            }
            self.pending_udp.lock().await.remove(&addr);
            self.sessions_udp.lock().await.insert(
                addr,
                Session {
                    pk,
                    nonce,
                    at: Instant::now(),
                },
            );
            return UdpAction::Proved;
        }
        if let Some(signed) = envelope::decode_client_signed(buf) {
            let session = self.sessions_udp.lock().await.get(&addr).cloned();
            let Some(session) = session else {
                return UdpAction::Drop;
            };
            if session.pk != signed.pk || session.nonce != signed.nonce {
                return UdpAction::Drop;
            }
            if !self.registry.is_active_pk(&signed.pk).await {
                self.sessions_udp.lock().await.remove(&addr);
                return UdpAction::Drop;
            }
            self.sessions_udp.lock().await.get_mut(&addr).map(|s| s.at = Instant::now());
            return UdpAction::Inner {
                pk: signed.pk,
                bytes: signed.inner,
            };
        }
        UdpAction::Drop
    }

    pub async fn session_pk(&self, addr: SocketAddr) -> Option<[u8; PK_LEN]> {
        if let Some(pk) = self.sessions_udp.lock().await.get(&addr).map(|s| s.pk) {
            return Some(pk);
        }
        self.tcp_pk.lock().await.get(&addr).copied()
    }

    pub async fn set_tcp_pk(&self, addr: SocketAddr, pk: [u8; PK_LEN]) {
        self.tcp_pk.lock().await.insert(addr, pk);
    }

    pub async fn clear_tcp_pk(&self, addr: SocketAddr) {
        self.tcp_pk.lock().await.remove(&addr);
    }

    pub async fn grant_for(&self, uuid: &str, pk: &[u8; PK_LEN]) -> Vec<u8> {
        let role = self
            .registry
            .device_by_pk(pk)
            .await
            .map(|d| d.role)
            .unwrap_or_else(|| "customer".into());
        crate::tuskdesk::grant::mint_grant(&self.grant, uuid, pk, &role)
    }

    async fn gc(&self) {
        self.pending_udp
            .lock()
            .await
            .retain(|_, p| p.at.elapsed() < CHALLENGE_TTL);
        self.sessions_udp
            .lock()
            .await
            .retain(|_, s| s.at.elapsed() < SESSION_TTL);
    }
}

pub enum UdpAction {
    Reply(Vec<u8>),
    Proved,
    Inner { pk: [u8; PK_LEN], bytes: Vec<u8> },
    Drop,
}

pub struct TcpAuth {
    pub pending: Option<PendingTcp>,
    pub session: Option<SessionTcp>,
}

pub struct PendingTcp {
    pub pk: [u8; PK_LEN],
    pub nonce: [u8; NONCE_LEN],
}

pub struct SessionTcp {
    pub pk: [u8; PK_LEN],
    pub nonce: [u8; NONCE_LEN],
}

impl TcpAuth {
    pub fn new() -> Self {
        Self {
            pending: None,
            session: None,
        }
    }
}

pub async fn tcp_handle(gate: &Gate, auth: &mut TcpAuth, buf: &[u8]) -> UdpAction {
    if let Some(pk) = envelope::decode_hello(buf) {
        if !gate.registry.is_active_pk(&pk).await {
            return UdpAction::Reply(envelope::encode_reject("installation is not admitted"));
        }
        let nonce = random_nonce();
        auth.pending = Some(PendingTcp { pk, nonce });
        auth.session = None;
        return UdpAction::Reply(envelope::encode_challenge(&nonce, &gate.server_sk));
    }
    if let Some((pk, nonce, sig)) = envelope::decode_proof(buf) {
        let Some(pending) = auth.pending.as_ref() else {
            return UdpAction::Drop;
        };
        if pending.pk != pk || pending.nonce != nonce || !envelope::verify_proof(&pk, &nonce, &sig) {
            return UdpAction::Drop;
        }
        if !gate.registry.is_active_pk(&pk).await {
            return UdpAction::Reply(envelope::encode_reject("installation is not admitted"));
        }
        auth.session = Some(SessionTcp { pk, nonce });
        auth.pending = None;
        return UdpAction::Proved;
    }
    if let Some(signed) = envelope::decode_client_signed(buf) {
        let Some(session) = auth.session.as_ref() else {
            return UdpAction::Drop;
        };
        if session.pk != signed.pk || session.nonce != signed.nonce {
            return UdpAction::Drop;
        }
        if !gate.registry.is_active_pk(&signed.pk).await {
            auth.session = None;
            return UdpAction::Drop;
        }
        return UdpAction::Inner {
            pk: signed.pk,
            bytes: signed.inner,
        };
    }
    UdpAction::Drop
}

fn random_nonce() -> [u8; NONCE_LEN] {
    let mut nonce = [0u8; NONCE_LEN];
    sodiumoxide::randombytes::randombytes_into(&mut nonce);
    nonce
}

static GATE: once_cell::sync::OnceCell<Arc<Gate>> = once_cell::sync::OnceCell::new();

pub fn set_gate(gate: Arc<Gate>) {
    let _ = GATE.set(gate);
}

pub fn gate() -> Arc<Gate> {
    GATE.get().expect("tuskdesk gate").clone()
}

pub fn gate_opt() -> Option<Arc<Gate>> {
    GATE.get().cloned()
}
