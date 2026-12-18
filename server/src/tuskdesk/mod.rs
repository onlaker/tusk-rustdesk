pub mod envelope;
pub mod gate;
pub mod grant;
pub mod registry;

use hbb_common::protobuf::Message as _;
use hbb_common::rendezvous_proto::{rendezvous_message, RendezvousMessage};

pub fn rustdesk_id_from_inner(bytes: &[u8]) -> Option<String> {
    let msg = RendezvousMessage::parse_from_bytes(bytes).ok()?;
    match msg.union {
        Some(rendezvous_message::Union::RegisterPeer(rp)) if !rp.id.is_empty() => Some(rp.id),
        Some(rendezvous_message::Union::RegisterPk(rk)) if !rk.id.is_empty() => Some(rk.id),
        _ => None,
    }
}

pub fn request_relay_uuid(bytes: &[u8]) -> Option<String> {
    let msg = RendezvousMessage::parse_from_bytes(bytes).ok()?;
    match msg.union {
        Some(rendezvous_message::Union::RequestRelay(rf)) if !rf.uuid.is_empty() => Some(rf.uuid),
        _ => None,
    }
}

pub fn request_relay_id(bytes: &[u8]) -> Option<String> {
    let msg = RendezvousMessage::parse_from_bytes(bytes).ok()?;
    match msg.union {
        Some(rendezvous_message::Union::RequestRelay(rf)) if !rf.id.is_empty() => Some(rf.id),
        _ => None,
    }
}
