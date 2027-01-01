//! Bounded MessagePack codec and versioned CRC-32 envelope.

use crate::{
    Result,
    model::{Node, NodeRef},
};

const MAGIC: &[u8; 8] = b"RIMEMP\x01\0";
pub(crate) const HEADER: usize = 20;
pub(crate) const MAX_BYTES: usize = 64 * 1024 * 1024;
const MAX_NODES: usize = 2_000_000;
const MAX_DEPTH: usize = 128;

fn check_depth(depth: usize) -> Result<()> {
    if depth > MAX_DEPTH {
        return Err("cache nesting limit exceeded".into());
    }
    Ok(())
}

// ConfigValue and map keys are byte strings, never coerced to numeric/bool types.
fn encode_node<'a>(
    nodes: &mut impl Iterator<Item = Result<NodeRef<'a>>>,
    out: &mut Vec<u8>,
    depth: usize,
) -> Result<()> {
    check_depth(depth)?;
    let node = nodes.next().transpose()?.ok_or("incomplete node tree")?;
    match node {
        NodeRef::Null => rmp::encode::write_nil(out)?,
        NodeRef::Scalar(bytes) => rmp::encode::write_bin(out, bytes)?,
        NodeRef::List(count) => {
            rmp::encode::write_array_len(out, count)?;
            for _ in 0..count {
                encode_node(nodes, out, depth + 1)?;
            }
        }
        NodeRef::Map(count) => {
            rmp::encode::write_map_len(out, count)?;
            for _ in 0..count {
                let key = nodes.next().transpose()?.ok_or("missing map key")?;
                let NodeRef::Scalar(bytes) = key else {
                    return Err("invalid map key".into());
                };
                rmp::encode::write_bin(out, bytes)?;
                encode_node(nodes, out, depth + 1)?;
            }
        }
    }
    if out.len() > MAX_BYTES {
        return Err("cache byte limit exceeded".into());
    }
    Ok(())
}

struct Decoder<'a, T> {
    input: &'a [u8],
    nodes: Vec<T>,
}

impl<'a, T: From<Node>> Decoder<'a, T> {
    fn take(&mut self, count: usize) -> Result<&'a [u8]> {
        let (head, tail) = self
            .input
            .split_at_checked(count)
            .ok_or("truncated cache")?;
        self.input = tail;
        Ok(head)
    }

    fn push(&mut self, node: Node) -> Result<()> {
        if self.nodes.len() >= MAX_NODES {
            return Err("cache node limit exceeded".into());
        }
        self.nodes.push(node.into());
        Ok(())
    }

    fn marker(&mut self) -> Result<rmp::Marker> {
        Ok(rmp::decode::read_marker(&mut self.input).map_err(|_| "missing MessagePack marker")?)
    }

    fn length(&mut self, size: usize) -> Result<u32> {
        let bytes = self.take(size)?;
        Ok(match size {
            1 => u32::from(bytes[0]),
            2 => u32::from(u16::from_be_bytes(bytes.try_into()?)),
            4 => u32::from_be_bytes(bytes.try_into()?),
            _ => return Err("invalid length field".into()),
        })
    }

    fn scalar(&mut self, marker: rmp::Marker) -> Result<Vec<u8>> {
        use rmp::Marker::*;
        let len = match marker {
            Bin8 => self.length(1)?,
            Bin16 => self.length(2)?,
            Bin32 => self.length(4)?,
            _ => return Err("expected byte string".into()),
        };
        Ok(self.take(len as usize)?.to_vec())
    }

    fn node(&mut self, depth: usize) -> Result<()> {
        use rmp::Marker::*;
        check_depth(depth)?;
        let marker = self.marker()?;
        let (is_map, count) = match marker {
            Null => return self.push(Node::Null),
            Bin8 | Bin16 | Bin32 => {
                let bytes = self.scalar(marker)?;
                return self.push(Node::Scalar(bytes));
            }
            FixArray(n) => (false, u32::from(n)),
            Array16 => (false, self.length(2)?),
            Array32 => (false, self.length(4)?),
            FixMap(n) => (true, u32::from(n)),
            Map16 => (true, self.length(2)?),
            Map32 => (true, self.length(4)?),
            _ => return Err("unsupported MessagePack type".into()),
        };
        let minimum = if is_map { 2 } else { 1 };
        if count as usize > self.input.len() / minimum
            || count as usize > (MAX_NODES - self.nodes.len()) / minimum
        {
            return Err("invalid collection length".into());
        }
        self.push(if is_map {
            Node::Map(count)
        } else {
            Node::List(count)
        })?;
        for _ in 0..count {
            if is_map {
                let marker = self.marker()?;
                let key = self.scalar(marker)?;
                self.push(Node::Scalar(key))?;
            }
            self.node(depth + 1)?;
        }
        Ok(())
    }
}

pub(crate) fn encode<'a>(
    mut nodes: impl ExactSizeIterator<Item = Result<NodeRef<'a>>>,
) -> Result<Vec<u8>> {
    if nodes.len() > MAX_NODES {
        return Err("cache node limit exceeded".into());
    }
    let mut payload = Vec::new();
    encode_node(&mut nodes, &mut payload, 0)?;
    if nodes.next().is_some() {
        return Err("trailing nodes".into());
    }
    let mut result = Vec::with_capacity(HEADER + payload.len());
    result.extend_from_slice(MAGIC);
    result.extend_from_slice(&(payload.len() as u64).to_le_bytes());
    result.extend_from_slice(&crc32fast::hash(&payload).to_le_bytes());
    result.extend_from_slice(&payload);
    Ok(result)
}

/// Convert each decoded node directly into the destination representation.
/// This fills the returned vector without an intermediate vector or copying
/// scalar bytes.
pub(crate) fn decode<T: From<Node>>(bytes: &[u8]) -> Result<Vec<T>> {
    if bytes.len() < HEADER || &bytes[..8] != MAGIC {
        return Err("invalid cache version or header".into());
    }
    let payload = &bytes[HEADER..];
    if payload.len() > MAX_BYTES
        || u64::from_le_bytes(bytes[8..16].try_into()?) != payload.len() as u64
        || u32::from_le_bytes(bytes[16..20].try_into()?) != crc32fast::hash(payload)
    {
        return Err("invalid cache length or checksum".into());
    }
    let mut decoder = Decoder {
        input: payload,
        nodes: Vec::new(),
    };
    decoder.node(0)?;
    if !decoder.input.is_empty() {
        return Err("trailing MessagePack data".into());
    }
    Ok(decoder.nodes)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scalar(bytes: &[u8]) -> Node {
        Node::Scalar(bytes.to_vec())
    }

    fn encode_tree(nodes: &[Node]) -> Result<Vec<u8>> {
        encode(nodes.iter().map(|node| Ok(node.into())))
    }

    #[test]
    fn preserves_byte_strings_and_structure() {
        let tree = vec![
            Node::Map(1),
            scalar(b"map/key"),
            Node::List(3),
            scalar(b"001"),
            scalar(&[0xff, 0, b'x']),
            Node::Null,
        ];
        let bytes = encode_tree(&tree).unwrap();
        let decoded: Vec<Node> = decode(&bytes).unwrap();
        assert_eq!(encode_tree(&decoded).unwrap(), bytes);
        assert!(matches!(&decoded[4], Node::Scalar(bytes) if bytes == &[0xff, 0, b'x']));
        for end in 0..bytes.len() {
            assert!(decode::<Node>(&bytes[..end]).is_err());
        }
        let mut corrupt = bytes;
        *corrupt.last_mut().unwrap() ^= 1;
        assert!(decode::<Node>(&corrupt).is_err());
    }

    #[test]
    fn rejects_invalid_tree() {
        assert!(encode_tree(&[]).is_err());
        assert!(encode_tree(&[scalar(b"a"), scalar(b"b")]).is_err());
    }

    #[test]
    fn rejects_malformed_payloads_even_with_valid_crc() {
        fn envelope(payload: &[u8]) -> Vec<u8> {
            let mut bytes = MAGIC.to_vec();
            bytes.extend_from_slice(&(payload.len() as u64).to_le_bytes());
            bytes.extend_from_slice(&crc32fast::hash(payload).to_le_bytes());
            bytes.extend_from_slice(payload);
            bytes
        }
        for malformed in [
            vec![0xc0, 0xc0],                   // trailing node
            vec![0xc3],                         // unsupported boolean
            vec![0xc6, 0xff, 0xff, 0xff, 0xff], // impossible binary length
            vec![0xdd, 0xff, 0xff, 0xff, 0xff], // impossible array length
            vec![0x81, 0xc0, 0xc0],             // null map key
        ] {
            assert!(decode::<Node>(&envelope(&malformed)).is_err());
        }
        let mut too_deep = vec![0x91; MAX_DEPTH + 1];
        too_deep.push(0xc0);
        assert!(decode::<Node>(&envelope(&too_deep)).is_err());
    }
}
