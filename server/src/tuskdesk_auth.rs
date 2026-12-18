//! Operator CLI and HTTPS activation API.
//! Activation codes are printed once. They are stored only as SHA-256 hashes.

mod tuskdesk;

use sodiumoxide::crypto::sign;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::sync::Arc;
use tuskdesk::envelope::now_secs;
use tuskdesk::registry::{hash_code, Registry};

fn main() {
    let _ = sodiumoxide::init();
    let args: Vec<String> = std::env::args().skip(1).collect();
    let cmd = args.first().map(|s| s.as_str()).unwrap_or("serve");
    let rt = tokio::runtime::Runtime::new().expect("runtime");
    let result = match cmd {
        "serve" => rt.block_on(serve()),
        "issue" => rt.block_on(issue(&args[1..])),
        "list" => rt.block_on(list()),
        "revoke" => rt.block_on(revoke(&args[1..])),
        "fingerprint" => fingerprint(),
        _ => {
            eprintln!("usage: tuskdesk-auth serve|issue|list|revoke|fingerprint");
            std::process::exit(2);
        }
    };
    if let Err(err) = result {
        eprintln!("{err}");
        std::process::exit(1);
    }
}

fn arg_value(args: &[String], name: &str) -> Option<String> {
    let mut i = 0;
    while i < args.len() {
        if args[i] == name {
            return args.get(i + 1).cloned();
        }
        if let Some(rest) = args[i].strip_prefix(&format!("{name}=")) {
            return Some(rest.to_owned());
        }
        i += 1;
    }
    None
}

async fn issue(args: &[String]) -> Result<(), String> {
    let role = arg_value(args, "--role").ok_or("--role customer|engineer is required")?;
    let label = arg_value(args, "--label").unwrap_or_default();
    let mut raw = [0u8; 64];
    sodiumoxide::randombytes::randombytes_into(&mut raw);
    let code = hex::encode(raw);
    let reg = Registry::open().await.map_err(|e| e.to_string())?;
    reg.issue_code(&role, &label, &code, now_secs() as i64).await?;
    println!("{code}");
    eprintln!("role={role} ttl=8h one-time; store this code outside git");
    let _ = hash_code(&code);
    Ok(())
}

async fn list() -> Result<(), String> {
    let reg = Registry::open().await.map_err(|e| e.to_string())?;
    for d in reg.list_devices().await? {
        println!(
            "{} {} {} {} {}",
            d.status, d.role, d.rustdesk_id, d.pk_hex, d.label
        );
    }
    Ok(())
}

async fn revoke(args: &[String]) -> Result<(), String> {
    let reg = Registry::open().await.map_err(|e| e.to_string())?;
    let now = now_secs() as i64;
    if let Some(pk) = arg_value(args, "--pk") {
        let ok = reg.revoke(&pk, now).await?;
        if !ok {
            return Err("no active device with that install key".into());
        }
        println!("revoked {pk}");
        return Ok(());
    }
    if let Some(id) = arg_value(args, "--id") {
        let ok = reg.revoke_id(&id, now).await?;
        if !ok {
            return Err("no active device with that rustdesk id".into());
        }
        println!("revoked id {id}");
        return Ok(());
    }
    Err("revoke needs --pk HEX or --id RUSTDESK_ID".into())
}

fn cert_paths() -> (String, String) {
    let cert = std::env::var("TUSKDESK_TLS_CERT").unwrap_or_else(|_| "tls/cert.pem".into());
    let key = std::env::var("TUSKDESK_TLS_KEY").unwrap_or_else(|_| "tls/key.pem".into());
    (cert, key)
}

fn fingerprint() -> Result<(), String> {
    let (cert, _) = cert_paths();
    let pem = std::fs::read(&cert).map_err(|e| format!("read {cert}: {e}"))?;
    let der = pem_cert_der(&pem).ok_or("certificate PEM has no CERTIFICATE block")?;
    use sha2::{Digest, Sha256};
    println!("{}", hex::encode(Sha256::digest(&der)));
    Ok(())
}

fn pem_cert_der(pem: &[u8]) -> Option<Vec<u8>> {
    let text = std::str::from_utf8(pem).ok()?;
    let start = text.find("-----BEGIN CERTIFICATE-----")?;
    let rest = &text[start + "-----BEGIN CERTIFICATE-----".len()..];
    let end = rest.find("-----END CERTIFICATE-----")?;
    let b64: String = rest[..end].chars().filter(|c| !c.is_whitespace()).collect();
    base64::decode(b64).ok()
}

async fn serve() -> Result<(), String> {
    let reg = Registry::open().await.map_err(|e| e.to_string())?;
    let (cert_path, key_path) = cert_paths();
    let certs = load_certs(&cert_path)?;
    let key = load_key(&key_path)?;
    let mut config = rustls::ServerConfig::builder()
        .with_no_client_auth()
        .with_single_cert(certs, key)
        .map_err(|e| e.to_string())?;
    config.alpn_protocols = vec![b"http/1.1".to_vec()];
    let acceptor = tokio_rustls::TlsAcceptor::from(Arc::new(config));
    let bind = std::env::var("TUSKDESK_ACTIVATION_BIND").unwrap_or_else(|_| "0.0.0.0:8443".into());
    let listener = tokio::net::TcpListener::bind(&bind)
        .await
        .map_err(|e| format!("bind {bind}: {e}"))?;
    log_line(&format!("activation https on {bind}"));
    loop {
        let (tcp, addr) = listener.accept().await.map_err(|e| e.to_string())?;
        let acceptor = acceptor.clone();
        let reg = reg.clone();
        tokio::spawn(async move {
            let Ok(mut tls) = acceptor.accept(tcp).await else {
                return;
            };
            let mut buf = vec![0u8; 16 * 1024];
            let n = match tokio::io::AsyncReadExt::read(&mut tls, &mut buf).await {
                Ok(n) => n,
                Err(_) => return,
            };
            let req = String::from_utf8_lossy(&buf[..n]);
            let (status, body) = handle_http(&reg, &req).await;
            let resp = format!(
                "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
            let _ = tokio::io::AsyncWriteExt::write_all(&mut tls, resp.as_bytes()).await;
            let _ = addr;
        });
    }
}

fn log_line(msg: &str) {
    eprintln!("{msg}");
}

async fn handle_http(reg: &Registry, req: &str) -> (&'static str, String) {
    let mut lines = req.split("\r\n");
    let start = lines.next().unwrap_or("");
    if start.starts_with("GET /health ") {
        return ("200 OK", "{\"ok\":true}".into());
    }
    if !start.starts_with("POST /v1/activate ") {
        return ("404 Not Found", "{\"error\":\"not found\"}".into());
    }
    let body = req.split("\r\n\r\n").nth(1).unwrap_or("");
    let parsed: serde_json::Value = match serde_json::from_str(body.trim_end_matches('\0')) {
        Ok(v) => v,
        Err(_) => return ("400 Bad Request", "{\"error\":\"invalid json\"}".into()),
    };
    let code = parsed.get("code").and_then(|v| v.as_str()).unwrap_or("");
    let pk_hex = parsed.get("public_key").and_then(|v| v.as_str()).unwrap_or("");
    let rustdesk_id = parsed
        .get("rustdesk_id")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    let expected_role = parsed
        .get("expected_role")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    let ts = parsed.get("ts").and_then(|v| v.as_u64()).unwrap_or(0);
    let sig_hex = parsed.get("signature").and_then(|v| v.as_str()).unwrap_or("");
    if code.len() != 128 || !code.chars().all(|c| c.is_ascii_hexdigit()) {
        return ("400 Bad Request", "{\"error\":\"activation code format\"}".into());
    }
    if expected_role != "customer" && expected_role != "engineer" {
        return (
            "400 Bad Request",
            "{\"error\":\"expected_role must be customer or engineer\"}".into(),
        );
    }
    let Ok(pk) = hex::decode(pk_hex) else {
        return ("400 Bad Request", "{\"error\":\"public key\"}".into());
    };
    let Ok(sig_bytes) = hex::decode(sig_hex) else {
        return ("400 Bad Request", "{\"error\":\"signature\"}".into());
    };
    let Ok(sig) = sign::Signature::from_bytes(&sig_bytes) else {
        return ("400 Bad Request", "{\"error\":\"signature\"}".into());
    };
    let Some(public) = sign::PublicKey::from_slice(&pk) else {
        return ("400 Bad Request", "{\"error\":\"public key\"}".into());
    };
    let now = now_secs();
    if ts.abs_diff(now) > 120 {
        return ("400 Bad Request", "{\"error\":\"clock skew\"}".into());
    }
    let mut msg = b"tuskdesk-activate-v1".to_vec();
    msg.extend_from_slice(code.as_bytes());
    msg.extend_from_slice(&pk);
    msg.extend_from_slice(&ts.to_be_bytes());
    msg.extend_from_slice(expected_role.as_bytes());
    if !sign::verify_detached(&sig, &msg, &public) {
        return ("403 Forbidden", "{\"error\":\"signature mismatch\"}".into());
    }
    match reg
        .activate(code, &pk, rustdesk_id, now as i64, expected_role)
        .await
    {
        Ok(device) => (
            "200 OK",
            format!(
                "{{\"ok\":true,\"role\":\"{}\",\"label\":{}}}",
                device.role,
                serde_json::to_string(&device.label).unwrap_or_else(|_| "\"\"".into())
            ),
        ),
        Err(err) => (
            "403 Forbidden",
            format!(
                "{{\"error\":{}}}",
                serde_json::to_string(&err).unwrap_or_else(|_| "\"rejected\"".into())
            ),
        ),
    }
}

fn load_certs(path: &str) -> Result<Vec<rustls::pki_types::CertificateDer<'static>>, String> {
    let file = std::fs::File::open(path).map_err(|e| format!("open {path}: {e}"))?;
    let mut reader = std::io::BufReader::new(file);
    rustls_pemfile::certs(&mut reader)
        .collect::<Result<Vec<_>, _>>()
        .map_err(|e| e.to_string())
}

fn load_key(path: &str) -> Result<rustls::pki_types::PrivateKeyDer<'static>, String> {
    let file = std::fs::File::open(path).map_err(|e| format!("open {path}: {e}"))?;
    let mut reader = std::io::BufReader::new(file);
    rustls_pemfile::private_key(&mut reader)
        .map_err(|e| e.to_string())?
        .ok_or_else(|| format!("no private key in {path}"))
}

#[allow(dead_code)]
fn _keep_std_imports() {
    let _ = TcpListener::bind("127.0.0.1:0");
    let _ = std::io::stdin().read(&mut [0u8; 0]);
    let _ = std::io::stdout().write(&[]);
}
