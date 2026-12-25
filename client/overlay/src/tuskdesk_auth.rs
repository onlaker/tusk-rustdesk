//! Tuskdesk 0.3.0 installation admission.
//! Per-install Ed25519 key, HTTPS activation, hbbs challenge-response, hbbr grants.
//! The activation code is never stored in the pack or the lock file.

use hbb_common::{
    anyhow::{anyhow, bail, Context},
    config::Config,
    log,
    protobuf::Message as _,
    rendezvous_proto::{rendezvous_message, RendezvousMessage},
    sodiumoxide::crypto::sign,
    udp::FramedSocket,
    AddrMangle, ResultType, Stream,
};
use sha2::{Digest, Sha256};
use std::{
    collections::HashMap,
    fs,
    net::SocketAddr,
    path::PathBuf,
    sync::Mutex,
    time::{SystemTime, UNIX_EPOCH},
};

const MAGIC: &[u8; 4] = b"TD03";
const KIND_HELLO: u8 = 1;
const KIND_CHALLENGE: u8 = 2;
const KIND_PROOF: u8 = 3;
const KIND_SIGNED: u8 = 4;
const KIND_REJECT: u8 = 5;
const KIND_RELAY: u8 = 6;

struct Session {
    nonce: [u8; 32],
}

lazy_static::lazy_static! {
    static ref UDP_SESSIONS: Mutex<HashMap<String, Session>> = Mutex::new(HashMap::new());
    static ref GRANTS: Mutex<HashMap<String, Vec<u8>>> = Mutex::new(HashMap::new());
    static ref MEDIATOR_NONCE: Mutex<Option<[u8; 32]>> = Mutex::new(None);
}

pub fn set_mediator_nonce(nonce: [u8; 32]) {
    *MEDIATOR_NONCE.lock().unwrap() = Some(nonce);
}

pub fn mediator_nonce() -> Result<[u8; 32]> {
    MEDIATOR_NONCE
        .lock()
        .unwrap()
        .ok_or_else(|| anyhow!("mediator admission has not completed"))
}

fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn data_dir() -> PathBuf {
    #[cfg(windows)]
    {
        PathBuf::from(r"C:\ProgramData\Tuskdesk")
    }
    #[cfg(not(windows))]
    {
        std::env::temp_dir().join("Tuskdesk")
    }
}

fn key_path() -> PathBuf {
    data_dir().join("install.sk")
}

fn activation_path() -> PathBuf {
    data_dir().join("activation.json")
}

fn lock_path() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    let dir = exe.parent()?;
    Some(dir.join("tuskdesk-lock.json"))
}

fn lock_field(name: &str) -> String {
    let Some(path) = lock_path() else {
        return String::new();
    };
    let Ok(raw) = fs::read_to_string(path) else {
        return String::new();
    };
    let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) else {
        return String::new();
    };
    v.get(name)
        .and_then(|x| x.as_str())
        .unwrap_or("")
        .trim()
        .to_owned()
}

fn server_pk() -> Result<sign::PublicKey> {
    let key = Config::get_option("key");
    let raw = hbb_common::base64::decode(key.trim()).context("server public key")?;
    sign::PublicKey::from_slice(&raw).ok_or_else(|| anyhow!("server public key length"))
}

type Result<T> = std::result::Result<T, hbb_common::anyhow::Error>;

pub fn ensure_install_key() -> Result<(sign::PublicKey, sign::SecretKey)> {
    let _ = hbb_common::sodiumoxide::init();
    let path = key_path();
    match fs::read(&path) {
        Ok(raw) if raw.len() == sign::SECRETKEYBYTES => {
            let sk = sign::SecretKey::from_slice(&raw).ok_or_else(|| anyhow!("install key"))?;
            let pk = sign::PublicKey::from_slice(&raw[32..]).ok_or_else(|| anyhow!("install pk"))?;
            // Re-apply ACL on load so an upgraded install grants Users read
            // without making the key writable.
            restrict_key_acl(&path);
            return Ok((pk, sk));
        }
        Ok(_) => {}
        Err(err) if err.kind() == std::io::ErrorKind::NotFound => {}
        Err(err) => {
            // Access denied must not be treated as a missing key: rewriting
            // would fail the same way and could hide the real ACL problem.
            return Err(err).context("read install key");
        }
    }
    fs::create_dir_all(data_dir())?;
    let (pk, sk) = sign::gen_keypair();
    fs::write(&path, &sk.0)?;
    restrict_key_acl(&path);
    Ok((pk, sk))
}

/// SYSTEM + Administrators full; LocalService and Users read. Users do not get
/// write. Re-applied on load so a normal unelevated GUI can complete admission.
fn restrict_key_acl(path: &PathBuf) {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        use std::sync::atomic::{AtomicBool, Ordering};
        // Handshake retries load the install key every few seconds. Re-running
        // icacls each time flashes a console on the desktop.
        static ACL_APPLIED: AtomicBool = AtomicBool::new(false);
        if ACL_APPLIED.swap(true, Ordering::SeqCst) {
            return;
        }
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        let dir = data_dir();
        let dir_s = dir.to_string_lossy().to_string();
        // Users need traverse/list on the data dir; password.txt stays admin-only.
        let _ = std::process::Command::new("icacls")
            .args([
                &dir_s,
                "/grant:r",
                "*S-1-5-32-545:(RX)",
                "/grant:r",
                "*S-1-5-19:(RX)",
            ])
            .creation_flags(CREATE_NO_WINDOW)
            .status();
        let p = path.to_string_lossy().to_string();
        let _ = std::process::Command::new("icacls")
            .args([
                &p,
                "/inheritance:r",
                "/grant:r",
                "*S-1-5-18:(F)",
                "/grant:r",
                "*S-1-5-32-544:(F)",
                "/grant:r",
                "*S-1-5-19:(R)",
                "/grant:r",
                "*S-1-5-32-545:(R)",
            ])
            .creation_flags(CREATE_NO_WINDOW)
            .status();
        restrict_activation_acl();
    }
    #[cfg(not(windows))]
    {
        let _ = path;
    }
}

fn restrict_activation_acl() {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        let activation = activation_path();
        if !activation.is_file() {
            return;
        }
        let a = activation.to_string_lossy().to_string();
        let _ = std::process::Command::new("icacls")
            .args([
                &a,
                "/inheritance:r",
                "/grant:r",
                "*S-1-5-18:(F)",
                "/grant:r",
                "*S-1-5-32-544:(F)",
                "/grant:r",
                "*S-1-5-32-545:(R)",
            ])
            .creation_flags(CREATE_NO_WINDOW)
            .status();
    }
}

pub fn is_activated() -> bool {
    activation_path().is_file() && key_path().is_file()
}

fn encode_hello(pk: &[u8; 32]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(MAGIC);
    out.push(KIND_HELLO);
    out.extend_from_slice(pk);
    out
}

fn decode_challenge(buf: &[u8], server: &sign::PublicKey) -> Result<[u8; 32]> {
    if buf.len() != 5 + 32 + 64 || &buf[..4] != MAGIC || buf[4] != KIND_CHALLENGE {
        if buf.len() >= 5 && &buf[..4] == MAGIC && buf[4] == KIND_REJECT {
            bail!("rendezvous rejected this installation");
        }
        bail!("expected Tuskdesk challenge");
    }
    let mut nonce = [0u8; 32];
    nonce.copy_from_slice(&buf[5..37]);
    let sig = sign::Signature::from_bytes(&buf[37..]).map_err(|_| anyhow!("challenge signature"))?;
    let mut msg = b"td-challenge".to_vec();
    msg.extend_from_slice(&nonce);
    if !sign::verify_detached(&sig, &msg, server) {
        bail!("challenge signature mismatch");
    }
    Ok(nonce)
}

fn encode_proof(pk: &[u8; 32], nonce: &[u8; 32], sk: &sign::SecretKey) -> Vec<u8> {
    let mut msg = b"td-proof".to_vec();
    msg.extend_from_slice(nonce);
    msg.extend_from_slice(pk);
    let sig = sign::sign_detached(&msg, sk);
    let mut out = Vec::new();
    out.extend_from_slice(MAGIC);
    out.push(KIND_PROOF);
    out.extend_from_slice(pk);
    out.extend_from_slice(nonce);
    out.extend_from_slice(&sig.to_bytes());
    out
}

fn encode_client_signed(pk: &[u8; 32], nonce: &[u8; 32], inner: &[u8], sk: &sign::SecretKey) -> Vec<u8> {
    let ts = now_secs();
    let mut msg = b"td-signed".to_vec();
    msg.extend_from_slice(&ts.to_be_bytes());
    msg.extend_from_slice(nonce);
    msg.extend_from_slice(inner);
    let sig = sign::sign_detached(&msg, sk);
    let mut out = Vec::new();
    out.extend_from_slice(MAGIC);
    out.push(KIND_SIGNED);
    out.push(1);
    out.extend_from_slice(pk);
    out.extend_from_slice(&ts.to_be_bytes());
    out.extend_from_slice(nonce);
    out.extend_from_slice(&sig.to_bytes());
    out.extend_from_slice(&(inner.len() as u32).to_be_bytes());
    out.extend_from_slice(inner);
    out
}

fn decode_server_signed(buf: &[u8], server: &sign::PublicKey) -> Result<(Vec<u8>, Vec<u8>)> {
    if buf.len() < 6 || &buf[..4] != MAGIC || buf[4] != KIND_SIGNED || buf[5] != 2 {
        bail!("expected Tuskdesk server frame");
    }
    let mut at = 6;
    if buf.len() < at + 8 + 64 {
        bail!("short server frame");
    }
    let mut ts_b = [0u8; 8];
    ts_b.copy_from_slice(&buf[at..at + 8]);
    let ts = u64::from_be_bytes(ts_b);
    at += 8;
    let sig = sign::Signature::from_bytes(&buf[at..at + 64]).map_err(|_| anyhow!("server signature"))?;
    at += 64;
    if buf.len() < at + 4 {
        bail!("short server frame");
    }
    let mut len_b = [0u8; 4];
    len_b.copy_from_slice(&buf[at..at + 4]);
    let ilen = u32::from_be_bytes(len_b) as usize;
    at += 4;
    if buf.len() < at + ilen + 4 {
        bail!("short server inner");
    }
    let inner = buf[at..at + ilen].to_vec();
    at += ilen;
    len_b.copy_from_slice(&buf[at..at + 4]);
    let elen = u32::from_be_bytes(len_b) as usize;
    at += 4;
    if buf.len() != at + elen {
        bail!("server frame length");
    }
    let extra = buf[at..].to_vec();
    if ts.abs_diff(now_secs()) > 120 {
        bail!("server frame clock skew");
    }
    let mut msg = b"td-server".to_vec();
    msg.extend_from_slice(&ts.to_be_bytes());
    msg.extend_from_slice(&inner);
    msg.extend_from_slice(&extra);
    if !sign::verify_detached(&sig, &msg, server) {
        bail!("server frame signature mismatch");
    }
    remember_grant(&inner, &extra);
    Ok((inner, extra))
}

fn remember_grant(inner: &[u8], extra: &[u8]) {
    if extra.is_empty() {
        return;
    }
    let Ok(msg) = RendezvousMessage::parse_from_bytes(inner) else {
        return;
    };
    let uuid = match msg.union {
        Some(rendezvous_message::Union::RequestRelay(rf)) => rf.uuid,
        Some(rendezvous_message::Union::RelayResponse(rr)) => rr.uuid,
        _ => String::new(),
    };
    if !uuid.is_empty() {
        GRANTS.lock().unwrap().insert(uuid, extra.to_vec());
    }
}

pub fn unwrap_server_frame(buf: &[u8]) -> Result<Vec<u8>> {
    let server = server_pk()?;
    let (inner, _) = decode_server_signed(buf, &server)?;
    Ok(inner)
}

fn session_key(addr: &str) -> String {
    addr.to_owned()
}

pub async fn udp_handshake(socket: &mut FramedSocket, addr: SocketAddr) -> ResultType<()> {
    let (pk, sk) = ensure_install_key()?;
    let server = server_pk()?;
    socket
        .send_bytes(encode_hello(&pk.0).into(), addr)
        .await?;
    let challenge = recv_udp(socket).await?;
    let nonce = decode_challenge(&challenge, &server)?;
    socket
        .send_bytes(encode_proof(&pk.0, &nonce, &sk).into(), addr)
        .await?;
    UDP_SESSIONS
        .lock()
        .unwrap()
        .insert(session_key(&addr.to_string()), Session { nonce });
    log::info!("Tuskdesk UDP admission complete");
    Ok(())
}

async fn recv_udp(socket: &mut FramedSocket) -> ResultType<Vec<u8>> {
    match socket.next_timeout(8_000).await {
        Some(Ok((bytes, _))) => Ok(bytes.to_vec()),
        Some(Err(err)) => bail!("udp handshake recv: {err}"),
        None => bail!("udp handshake timeout"),
    }
}

pub async fn udp_handshake_raw(socket: &hbb_common::tokio::net::UdpSocket, addr: SocketAddr) -> ResultType<()> {
    let (pk, sk) = ensure_install_key()?;
    let server = server_pk()?;
    socket.send_to(&encode_hello(&pk.0), addr).await?;
    let mut buf = vec![0u8; 2048];
    let (n, _) = hbb_common::timeout(8_000, socket.recv_from(&mut buf))
        .await
        .map_err(|_| anyhow!("udp punch handshake timeout"))??;
    let nonce = decode_challenge(&buf[..n], &server)?;
    socket
        .send_to(&encode_proof(&pk.0, &nonce, &sk), addr)
        .await?;
    UDP_SESSIONS
        .lock()
        .unwrap()
        .insert(session_key(&addr.to_string()), Session { nonce });
    Ok(())
}

pub fn wrap_udp(addr: &SocketAddr, inner: &[u8]) -> ResultType<Vec<u8>> {
    let (pk, sk) = ensure_install_key()?;
    let nonce = UDP_SESSIONS
        .lock()
        .unwrap()
        .get(&session_key(&addr.to_string()))
        .map(|s| s.nonce)
        .ok_or_else(|| anyhow!("UDP admission has not completed"))?;
    Ok(encode_client_signed(&pk.0, &nonce, inner, &sk))
}

pub async fn tcp_handshake(conn: &mut Stream) -> ResultType<[u8; 32]> {
    let (pk, sk) = ensure_install_key()?;
    let server = server_pk()?;
    conn.send_bytes(encode_hello(&pk.0).into()).await?;
    let challenge = match conn.next_timeout(8_000).await {
        Some(Ok(bytes)) => bytes.to_vec(),
        Some(Err(err)) => bail!("tcp handshake recv: {err}"),
        None => bail!("tcp handshake timeout"),
    };
    let nonce = decode_challenge(&challenge, &server)?;
    conn.send_bytes(encode_proof(&pk.0, &nonce, &sk).into())
        .await?;
    Ok(nonce)
}

pub fn wrap_tcp(nonce: &[u8; 32], inner: &[u8]) -> ResultType<Vec<u8>> {
    let (pk, sk) = ensure_install_key()?;
    Ok(encode_client_signed(&pk.0, nonce, inner, &sk))
}

pub async fn send_tcp_msg(conn: &mut Stream, nonce: &[u8; 32], msg: &impl MessageBytes) -> ResultType<()> {
    let inner = msg.write_bytes()?;
    let framed = wrap_tcp(nonce, &inner)?;
    conn.send_bytes(framed.into()).await
}

pub trait MessageBytes {
    fn write_bytes(&self) -> ResultType<Vec<u8>>;
}

impl MessageBytes for RendezvousMessage {
    fn write_bytes(&self) -> ResultType<Vec<u8>> {
        Ok(self.write_to_bytes()?)
    }
}

pub fn has_relay_grant(uuid: &str) -> bool {
    GRANTS.lock().unwrap().contains_key(uuid)
}

pub fn encode_relay_frame(uuid: &str, inner: &[u8]) -> ResultType<Vec<u8>> {
    let grant = GRANTS
        .lock()
        .unwrap()
        .get(uuid)
        .cloned()
        .ok_or_else(|| anyhow!("no relay grant for this session"))?;
    let mut out = Vec::new();
    out.extend_from_slice(MAGIC);
    out.push(KIND_RELAY);
    out.extend_from_slice(&(grant.len() as u32).to_be_bytes());
    out.extend_from_slice(&grant);
    out.extend_from_slice(&(inner.len() as u32).to_be_bytes());
    out.extend_from_slice(inner);
    Ok(out)
}

pub fn activate(code: &str, expect_role: &str) -> ResultType<String> {
    let code = code.trim().to_ascii_lowercase();
    if code.len() != 128 || !code.chars().all(|c| c.is_ascii_hexdigit()) {
        bail!("activation code must be 128 hex characters");
    }
    let expect_role = expect_role.trim().to_ascii_lowercase();
    if expect_role != "customer" && expect_role != "engineer" {
        bail!("pack role must be customer or engineer");
    }
    let (pk, sk) = ensure_install_key()?;
    let url = lock_field("activationUrl");
    if url.is_empty() {
        bail!("lock file has no activationUrl");
    }
    let fingerprint = lock_field("activationFingerprint").to_ascii_lowercase();
    let endpoint = format!("{}/v1/activate", url.trim_end_matches('/'));
    let health = format!("{}/health", url.trim_end_matches('/'));
    let client = reqwest::blocking::Client::builder()
        .danger_accept_invalid_certs(!fingerprint.is_empty())
        .tls_info(true)
        .timeout(std::time::Duration::from_secs(20))
        .build()?;
    let probe = client.get(&health).send().context("activation health")?;
    check_pin(&probe, &fingerprint)?;
    let ts = now_secs();
    // Server checks expected_role before redeeming; include it in the signed payload.
    let mut msg = b"tuskdesk-activate-v1".to_vec();
    msg.extend_from_slice(code.as_bytes());
    msg.extend_from_slice(&pk.0);
    msg.extend_from_slice(&ts.to_be_bytes());
    msg.extend_from_slice(expect_role.as_bytes());
    let sig = sign::sign_detached(&msg, &sk);
    let body = serde_json::json!({
        "code": code,
        "public_key": hex::encode(pk.0),
        "rustdesk_id": Config::get_id(),
        "expected_role": expect_role,
        "ts": ts,
        "signature": hex::encode(sig.to_bytes()),
    });
    let resp = client.post(&endpoint).json(&body).send().context("activation post")?;
    check_pin(&resp, &fingerprint)?;
    let status = resp.status();
    let text = resp.text().unwrap_or_default();
    if !status.is_success() {
        bail!("activation failed: {text}");
    }
    let parsed: serde_json::Value = serde_json::from_str(&text).unwrap_or(serde_json::Value::Null);
    let role = parsed
        .get("role")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_owned();
    if role != expect_role {
        bail!("activation role {role} does not match this pack ({expect_role})");
    }
    fs::create_dir_all(data_dir())?;
    let record = serde_json::json!({
        "role": role,
        "activated_at": ts,
        "public_key": hex::encode(pk.0),
    });
    fs::write(activation_path(), serde_json::to_vec_pretty(&record)?)?;
    restrict_activation_acl();
    Ok(role)
}

fn check_pin(resp: &reqwest::blocking::Response, fingerprint: &str) -> ResultType<()> {
    if fingerprint.is_empty() {
        return Ok(());
    }
    let info = resp
        .extensions()
        .get::<reqwest::tls::TlsInfo>()
        .ok_or_else(|| anyhow!("activation TLS info missing"))?;
    let der = info
        .peer_certificate()
        .ok_or_else(|| anyhow!("activation peer certificate missing"))?;
    let got = hex::encode(Sha256::digest(der));
    if got != fingerprint {
        bail!("activation certificate fingerprint mismatch");
    }
    Ok(())
}

pub fn cli_activate(args: &[String]) -> ResultType<()> {
    let code = args.get(1).map(|s| s.as_str()).unwrap_or("");
    let mut role = String::new();
    if let Some(i) = args.iter().position(|a| a == "--role") {
        role = args.get(i + 1).cloned().unwrap_or_default();
    }
    let got = activate(code, &role)?;
    println!("activated role={got}");
    Ok(())
}

// Keep AddrMangle referenced so overlay compile fails loudly if the import drifts.
#[allow(dead_code)]
fn _mangle(addr: SocketAddr) -> Vec<u8> {
    AddrMangle::encode(addr).into()
}
